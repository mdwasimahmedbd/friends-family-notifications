import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

import '../services/call_service.dart';
import '../services/ad_service.dart';

class CallScreen extends StatefulWidget {
  final String peerId;
  final String peerName;
  final String type;
  final String? incomingCallId;

  const CallScreen({
    super.key,
    required this.peerId,
    required this.peerName,
    required this.type,
    this.incomingCallId,
  });

  @override
  State<CallScreen> createState() => _CallScreenState();
}

class _CallScreenState extends State<CallScreen> {
  final CallService _service = CallService();
  final RTCVideoRenderer _localRenderer = RTCVideoRenderer();
  final RTCVideoRenderer _remoteRenderer = RTCVideoRenderer();

  bool _muted = false;
  bool _cameraEnabled = true;
  bool _initializing = true;
  bool _ending = false;
  bool _callWasConnected = false;

  String _status = 'Connecting...';
  String? _error;

  Timer? _durationTimer;
  Timer? _terminalTimer;
  DateTime? _connectedAt;
  int _durationSeconds = 0;

  static const Color _purple = Color(0xFF6757E8);

  @override
  void initState() {
    super.initState();
    _initializeCall();
  }

  Future<void> _initializeCall() async {
    try {
      await _localRenderer.initialize();
      await _remoteRenderer.initialize();

      _service.onRemoteStream = (stream) {
        _remoteRenderer.srcObject = stream;
        if (mounted) setState(() {});
      };

      _service.onCallStatus = (status) {
        if (!mounted) return;

        setState(() {
          _status = switch (status) {
            'ringing' => 'Calling...',
            'accepted' => 'Call accepted',
            'connected' => 'Connected',
            'disconnected' => 'Reconnecting...',
            'failed' => 'Connection failed',
            'rejected' => 'Call rejected',
            'missed' => 'Missed call',
            'ended' => 'Call ended',
            _ => status,
          };
        });

        if (status == 'connected' && _connectedAt == null) {
          _callWasConnected = true;
          _connectedAt = DateTime.now();
          _durationTimer = Timer.periodic(
            const Duration(seconds: 1),
            (_) {
              if (!mounted || _connectedAt == null) return;
              setState(() {
                _durationSeconds =
                    DateTime.now().difference(_connectedAt!).inSeconds;
              });
            },
          );
        }

        if (const {'ended', 'rejected', 'missed', 'failed'}
            .contains(status) && !_ending) {
          _terminalTimer?.cancel();
          _terminalTimer = Timer(const Duration(seconds: 2), () async {
            if (!mounted || _ending) return;
            _ending = true;
            try {
              await _service.dispose();
            } catch (_) {}

            if (!mounted) return;

            if (_callWasConnected) {
              AdService.showInterstitial(
                onComplete: () {
                  if (mounted) Navigator.of(context).pop();
                },
              );
            } else {
              Navigator.of(context).pop();
            }
          });
        }
      };

      if (widget.incomingCallId != null) {
        await _service.acceptCall(widget.incomingCallId!);
      } else {
        await _service.startCall(
          peerId: widget.peerId,
          type: widget.type,
        );
      }

      if (!mounted) return;

      _localRenderer.srcObject = _service.localStream;

      setState(() {
        _initializing = false;
        _status = widget.incomingCallId == null
            ? 'Calling...'
            : 'Call accepted';
        _cameraEnabled = widget.type == 'video';
      });
    } catch (e) {
      try {
        await _service.dispose();
      } catch (_) {}
      if (!mounted) return;
      setState(() {
        _initializing = false;
        _error = e.toString();
        _status = 'Could not start call';
      });
    }
  }

  String get _formattedDuration {
    final minutes = (_durationSeconds ~/ 60).toString().padLeft(2, '0');
    final seconds = (_durationSeconds % 60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }

  Future<void> _toggleMicrophone() async {
    final next = !_muted;
    await _service.setMicrophoneEnabled(!next);
    if (mounted) setState(() => _muted = next);
  }

  Future<void> _toggleCamera() async {
    final next = !_cameraEnabled;
    await _service.setCameraEnabled(next);
    if (mounted) setState(() => _cameraEnabled = next);
  }

  Future<void> _endCall() async {
    if (_ending) return;
    _ending = true;

    try {
      await _service.endCall();
    } catch (e) {
      _error = 'Could not end call: $e';
    }

    if (!mounted) return;

    if (_callWasConnected) {
      AdService.showInterstitial(
        onComplete: () {
          if (mounted) Navigator.of(context).pop();
        },
      );
    } else {
      Navigator.of(context).pop();
    }
  }

  @override
  void dispose() {
    _durationTimer?.cancel();
    _terminalTimer?.cancel();
    unawaited(_service.dispose());
    _localRenderer.srcObject = null;
    _remoteRenderer.srcObject = null;
    unawaited(_localRenderer.dispose());
    unawaited(_remoteRenderer.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isVideo = widget.type == 'video';

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) _endCall();
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
          backgroundColor: Colors.black,
          foregroundColor: Colors.white,
          title: Text(isVideo ? 'Video call' : 'Audio call'),
          leading: IconButton(
            icon: const Icon(Icons.call_end),
            onPressed: _endCall,
          ),
        ),
        body: SafeArea(
          child: Column(
            children: [
              Expanded(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (isVideo && _remoteRenderer.srcObject != null)
                      RTCVideoView(
                        _remoteRenderer,
                        objectFit:
                            RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
                      )
                    else
                      Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            CircleAvatar(
                              radius: 55,
                              backgroundColor: _purple,
                              child: Text(
                                widget.peerName.isEmpty
                                    ? '?'
                                    : widget.peerName[0].toUpperCase(),
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 42,
                                ),
                              ),
                            ),
                            const SizedBox(height: 20),
                            Text(
                              widget.peerName,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 23,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            const SizedBox(height: 10),
                            Text(
                              _status,
                              style: const TextStyle(color: Colors.white70),
                            ),
                            if (_connectedAt != null)
                              Padding(
                                padding: const EdgeInsets.only(top: 8),
                                child: Text(
                                  _formattedDuration,
                                  style: const TextStyle(
                                    color: Colors.white70,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    if (isVideo && _localRenderer.srcObject != null)
                      Positioned(
                        right: 14,
                        top: 14,
                        width: 112,
                        height: 160,
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(12),
                          child: RTCVideoView(
                            _localRenderer,
                            mirror: true,
                            objectFit:
                                RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
                          ),
                        ),
                      ),
                    if (_initializing)
                      const Center(
                        child: CircularProgressIndicator(color: Colors.white),
                      ),
                    if (_error != null)
                      Positioned(
                        left: 16,
                        right: 16,
                        bottom: 16,
                        child: Text(
                          _error!,
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: Colors.redAccent),
                        ),
                      ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 28),
                child: Column(
                  children: [
                    if (isVideo || _connectedAt != null)
                      Text(
                        _connectedAt == null
                            ? _status
                            : _formattedDuration,
                        style: const TextStyle(color: Colors.white70),
                      ),
                    const SizedBox(height: 20),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: [
                        _controlButton(
                          icon: _muted ? Icons.mic_off : Icons.mic,
                          label: _muted ? 'Unmute' : 'Mute',
                          onPressed: _toggleMicrophone,
                        ),
                        if (isVideo)
                          _controlButton(
                            icon: _cameraEnabled
                                ? Icons.videocam
                                : Icons.videocam_off,
                            label: _cameraEnabled ? 'Camera' : 'Camera off',
                            onPressed: _toggleCamera,
                          ),
                        _controlButton(
                          icon: Icons.call_end,
                          label: 'End',
                          color: Colors.red,
                          onPressed: _endCall,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _controlButton({
    required IconData icon,
    required String label,
    required VoidCallback onPressed,
    Color color = const Color(0xFF333333),
  }) {
    return Column(
      children: [
        IconButton.filled(
          onPressed: onPressed,
          style: IconButton.styleFrom(
            backgroundColor: color,
            foregroundColor: Colors.white,
            fixedSize: const Size(58, 58),
          ),
          icon: Icon(icon, size: 25),
        ),
        const SizedBox(height: 6),
        Text(label, style: const TextStyle(color: Colors.white70)),
      ],
    );
  }
}
