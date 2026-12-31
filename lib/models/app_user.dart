class AppUser {
  final String uid;
  final String username;
  final String displayName;
  final String? photoUrl;
  final String? homeNote;
  final bool notificationsEnabled;

  const AppUser({
    required this.uid,
    required this.username,
    required this.displayName,
    this.photoUrl,
    this.homeNote,
    this.notificationsEnabled = false,
  });

  Map<String, dynamic> toMap() => {
    'uid': uid,
    'username': username,
    'displayName': displayName,
    'photoUrl': photoUrl,
    'homeNote': homeNote,
    'notificationsEnabled': notificationsEnabled,
  };

  factory AppUser.fromMap(Map<String, dynamic> map) => AppUser(
    uid: map['uid'] as String? ?? '',
    username: map['username'] as String? ?? '',
    displayName: map['displayName'] as String? ?? 'Friend',
    photoUrl: map['photoUrl'] as String?,
    homeNote: map['homeNote'] as String?,
    notificationsEnabled: map['notificationsEnabled'] as bool? ?? false,
  );
}
