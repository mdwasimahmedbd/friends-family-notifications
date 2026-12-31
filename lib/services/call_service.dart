import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'notification_service.dart';

class CallService {
  final FirebaseFirestore _db = FirebaseFirestore.instance;
  final FirebaseAuth _auth = FirebaseAuth.instance;

  RTCPeerConnection? _peerConnection;
  MediaStream? localStream;
  MediaStream? remoteStream;

  String? callId;
  String? callType;

  StreamSubscription? _callSubscription;
  StreamSubscription? _candidateSubscription;

  final Set<String> _receivedCandidates = {};
  final List<RTCIceCandidate> _pendingCandidates = [];
  bool _answerApplied = false;

  Function(MediaStream stream)? onRemoteStream;
  Function(String status)? onCallStatus;

  String get _uid {
    final user = _auth.currentUser;
    if (user == null) {
      throw StateError('User is not authenticated.');
    }
    return user.uid;
  }

  DocumentReference<Map<String, dynamic>> _callRef(String id) {
    return _db.collection('calls').doc(id);
  }

  Future<RTCPeerConnection> _createPeerConnection(
    String id, {
    required bool isCaller,
  }) async {
    final configuration = <String, dynamic>{
      'iceServers': [
        {'urls': 'stun:stun.l.google.com:19302'},
      ],
    };

    final peer = await createPeerConnection(configuration);
    _peerConnection = peer;

    final constraints = <String, dynamic>{
      'audio': true,
      'video': callType == 'video'
          ? {
              'facingMode': 'user',
              'width': 640,
              'height': 480,
              'frameRate': 24,
            }
          : false,
    };

    localStream = await navigator.mediaDevices.getUserMedia(constraints);

    for (final track in localStream!.getTracks()) {
      await peer.addTrack(track, localStream!);
    }

    peer.onTrack = (event) {
      if (event.streams.isNotEmpty) {
        remoteStream = event.streams.first;
        onRemoteStream?.call(remoteStream!);
      }
    };

    peer.onIceCandidate = (candidate) {
      if (candidate.candidate == null || candidate.candidate!.isEmpty) {
        return;
      }

      final collection = isCaller
          ? 'callerCandidates'
          : 'calleeCandidates';

      unawaited(
        _callRef(id).collection(collection).add({
          'candidate': candidate.candidate,
          'sdpMid': candidate.sdpMid,
          'sdpMLineIndex': candidate.sdpMLineIndex,
        }).then<void>(
          (_) {},
          onError: (Object error) {},
        ),
      );
    };

    peer.onConnectionState = (state) {
      if (state == RTCPeerConnectionState.RTCPeerConnectionStateConnected) {
        onCallStatus?.call('connected');
      } else if (state ==
          RTCPeerConnectionState.RTCPeerConnectionStateDisconnected) {
        onCallStatus?.call('disconnected');
      } else if (state ==
          RTCPeerConnectionState.RTCPeerConnectionStateFailed) {
        onCallStatus?.call('failed');
      } else if (state ==
          RTCPeerConnectionState.RTCPeerConnectionStateClosed) {
        onCallStatus?.call('ended');
      }
    };

    return peer;
  }

  Future<String> startCall({
    required String peerId,
    required String type,
  }) async {
    if (peerId.trim().isEmpty || peerId == _uid) {
      throw ArgumentError('Invalid call recipient.');
    }
    if (type != 'audio' && type != 'video') {
      throw ArgumentError('Call type must be audio or video.');
    }

    _answerApplied = false;
    _receivedCandidates.clear();
    _pendingCandidates.clear();

    callType = type;

    final reference = _db.collection('calls').doc();
    callId = reference.id;

    await reference.set({
      'callerId': _uid,
      'calleeId': peerId,
      'participantIds': [_uid, peerId],
      'type': type,
      'status': 'ringing',
      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    });

    try {
      final peer = await _createPeerConnection(
        reference.id,
        isCaller: true,
      );

      final offer = await peer.createOffer();
      await peer.setLocalDescription(offer);

      await reference.update({
        'offer': {
          'sdp': offer.sdp,
          'type': offer.type,
        },
        'updatedAt': FieldValue.serverTimestamp(),
      });

      _watchCallDocument(reference.id);
      _listenForRemoteCandidates(reference.id, 'calleeCandidates');

      await NotificationService.instance.notifyCall(reference.id);

      return reference.id;
    } catch (error) {
      try {
        await reference.update({
          'status': 'failed',
          'updatedAt': FieldValue.serverTimestamp(),
        });
      } catch (_) {}

      await dispose();
      rethrow;
    }
  }

  Future<void> acceptCall(String id) async {
    _answerApplied = false;
    _receivedCandidates.clear();
    _pendingCandidates.clear();

    final reference = _callRef(id);
    final snapshot = await reference.get();

    if (!snapshot.exists) {
      throw StateError('Call does not exist.');
    }

    final data = snapshot.data()!;
    if (data['calleeId'] != _uid || data['status'] != 'ringing') {
      throw StateError('This call cannot be accepted.');
    }

    callId = id;
    callType = data['type'] as String?;

    final offerData = data['offer'];
    if (offerData is! Map ||
        offerData['sdp'] is! String ||
        offerData['type'] is! String) {
      throw StateError('Call offer is not ready yet.');
    }

    try {
      final peer = await _createPeerConnection(
        id,
        isCaller: false,
      );

      await peer.setRemoteDescription(
        RTCSessionDescription(
          offerData['sdp'] as String,
          offerData['type'] as String,
        ),
      );

      await _flushPendingCandidates(peer);
      _listenForRemoteCandidates(id, 'callerCandidates');

      final answer = await peer.createAnswer();
      await peer.setLocalDescription(answer);

      await reference.update({
        'answer': {
          'sdp': answer.sdp,
          'type': answer.type,
        },
        'status': 'accepted',
        'updatedAt': FieldValue.serverTimestamp(),
      });

      _watchCallDocument(id);
    } catch (error) {
      try {
        await reference.update({
          'status': 'failed',
          'updatedAt': FieldValue.serverTimestamp(),
        });
      } catch (_) {}

      try {
        await dispose();
      } catch (_) {}

      rethrow;
    }
  }

  void _watchCallDocument(String id) {
    _callSubscription?.cancel();

    _callSubscription = _callRef(id).snapshots().listen(
      (snapshot) async {
        if (!snapshot.exists) return;

        final data = snapshot.data()!;
        final status = data['status'];

        if (status is String) {
          onCallStatus?.call(status);
        }

        final answerData = data['answer'];

        if (data['callerId'] != _uid ||
            answerData is! Map ||
            answerData['sdp'] is! String ||
            answerData['type'] is! String) {
          return;
        }

        final peer = _peerConnection;
        if (peer == null || _answerApplied) return;

        _answerApplied = true;

        try {
          final remoteDescription = await peer.getRemoteDescription();

          if (remoteDescription != null) return;

          await peer.setRemoteDescription(
            RTCSessionDescription(
              answerData['sdp'] as String,
              answerData['type'] as String,
            ),
          );

          await _flushPendingCandidates(peer);
        } catch (_) {
          _answerApplied = false;

          try {
            await _callRef(id).update({
              'status': 'failed',
              'updatedAt': FieldValue.serverTimestamp(),
            });
          } catch (_) {}

          onCallStatus?.call('failed');
        }
      },
      onError: (Object error) {
        onCallStatus?.call('failed');
      },
    );
  }

  void _listenForRemoteCandidates(String id, String collection) {
    _candidateSubscription?.cancel();

    _candidateSubscription = _callRef(id)
        .collection(collection)
        .snapshots()
        .listen((snapshot) {
      for (final change in snapshot.docChanges) {
        if (change.type != DocumentChangeType.added) continue;

        final candidateId = change.doc.id;
        if (!_receivedCandidates.add(candidateId)) continue;

        final data = change.doc.data();
        if (data == null) continue;
        final candidateText = data['candidate'];

        if (candidateText is! String) continue;

        final candidate = RTCIceCandidate(
          candidateText,
          data['sdpMid'] as String?,
          (data['sdpMLineIndex'] as num?)?.toInt(),
        );

        final peer = _peerConnection;
        if (peer == null) {
          _pendingCandidates.add(candidate);
          continue;
        }

        unawaited(() async {
          try {
            final description = await peer.getRemoteDescription();

            if (description == null) {
              _pendingCandidates.add(candidate);
            } else {
              await peer.addCandidate(candidate);
            }
          } catch (_) {
            _pendingCandidates.add(candidate);
          }
        }());
      }
    });
  }

  Future<void> _flushPendingCandidates(
    RTCPeerConnection peer,
  ) async {
    final candidates = List<RTCIceCandidate>.from(_pendingCandidates);
    _pendingCandidates.clear();

    for (final candidate in candidates) {
      await peer.addCandidate(candidate);
    }
  }

  Stream<List<QueryDocumentSnapshot<Map<String, dynamic>>>>
      watchIncomingCalls() {
    return _db
        .collection('calls')
        .where('participantIds', arrayContains: _uid)
        .snapshots()
        .map((snapshot) => snapshot.docs.where((doc) {
              final data = doc.data();
              return data['calleeId'] == _uid &&
                  data['status'] == 'ringing' &&
                  data['offer'] is Map &&
                  (data['offer'] as Map)['sdp'] is String &&
                  (data['offer'] as Map)['type'] is String;
            }).toList());
  }

  Stream<List<QueryDocumentSnapshot<Map<String, dynamic>>>>
      watchCallHistory() {
    return _db
        .collection('calls')
        .where('participantIds', arrayContains: _uid)
        .snapshots()
        .map((snapshot) {
          final calls = snapshot.docs.toList();
          calls.sort((a, b) {
            final aTime = a.data()['createdAt'] as Timestamp?;
            final bTime = b.data()['createdAt'] as Timestamp?;
            return (bTime?.millisecondsSinceEpoch ?? 0)
                .compareTo(aTime?.millisecondsSinceEpoch ?? 0);
          });
          return calls;
        });
  }

  Stream<DocumentSnapshot<Map<String, dynamic>>> watchCall(String id) {
    return _callRef(id).snapshots();
  }

  Future<void> rejectCall(String id) async {
    final reference = _callRef(id);
    final snapshot = await reference.get();

    if (!snapshot.exists ||
        snapshot.data()?['calleeId'] != _uid) {
      throw StateError('You cannot reject this call.');
    }

    await reference.update({
      'status': 'rejected',
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  Future<void> setMicrophoneEnabled(bool enabled) async {
    final stream = localStream;
    if (stream == null) return;

    for (final track in stream.getAudioTracks()) {
      track.enabled = enabled;
    }
  }

  Future<void> setCameraEnabled(bool enabled) async {
    final stream = localStream;
    if (stream == null) return;

    for (final track in stream.getVideoTracks()) {
      track.enabled = enabled;
    }
  }

  Future<void> endCall() async {
    final id = callId;
    if (id == null) return;

    final reference = _callRef(id);
    final snapshot = await reference.get();

    if (snapshot.exists &&
        (snapshot.data()?['participantIds'] as List).contains(_uid)) {
      final status = snapshot.data()?['status'];
      if (status != 'ended' &&
          status != 'rejected' &&
          status != 'missed') {
        await reference.update({
          'status': 'ended',
          'updatedAt': FieldValue.serverTimestamp(),
        });
      }
    }

    await dispose();
  }

  Future<void> dispose() async {
    await _callSubscription?.cancel();
    await _candidateSubscription?.cancel();

    _callSubscription = null;
    _candidateSubscription = null;

    onRemoteStream = null;
    onCallStatus = null;

    for (final track in localStream?.getTracks() ?? <MediaStreamTrack>[]) {
      await track.stop();
    }

    await localStream?.dispose();
    await remoteStream?.dispose();
    await _peerConnection?.close();

    localStream = null;
    remoteStream = null;
    _peerConnection = null;
    callId = null;
    callType = null;

    _receivedCandidates.clear();
    _pendingCandidates.clear();
    _answerApplied = false;
  }
}
