# Friend's & Family

Flutter starter project for an Android + iOS social communication app inspired by Telegram, Messenger and Instagram.

## Product decisions
- No News Feed.
- Main areas: Home, Chats, Stories, Calls, Profile.
- No phone OTP in the initial onboarding plan.
- Guest account is scaffolded through Firebase Anonymous Authentication.
- Ads are planned in exactly six places:
  1. Home banner
  2. Native ad between chat-list rows
  3. Sponsored story placement
  4. Profile banner
  5. Interstitial after audio call ends
  6. Interstitial after video call ends
- No ads during active audio/video calls or inside private/group message content.

## Requirements
- Flutter SDK (current stable)
- Android Studio / Android SDK for Android builds
- macOS + Xcode for iOS builds
- Firebase project for backend services

## Run locally
```bash
flutter doctor
flutter pub get
flutter run
```

## Firebase setup
1. Create a Firebase project.
2. Add Android and iOS apps in Firebase Console.
3. Enable Anonymous Authentication (if using guest mode).
4. Create Firestore and Storage.
5. Install FlutterFire CLI in a supported development environment:
   ```bash
   dart pub global activate flutterfire_cli
   flutterfire configure
   ```
6. Use the generated `firebase_options.dart` and initialize Firebase with
   `DefaultFirebaseOptions.currentPlatform` in `lib/services/firebase_bootstrap.dart`.
7. Replace deny-by-default rules only after writing and testing secure rules.
8. Do not commit private service credentials or signing keys.

## AdMob setup
- Register Android/iOS app IDs in AdMob.
- Add platform-specific AdMob app IDs to AndroidManifest.xml and Info.plist.
- Use Google test ad unit IDs during development.
- Implement consent/privacy messaging where required.
- Only show post-call interstitial after call teardown has completed and the user has a clear way to continue.
- Respect frequency caps and all AdMob policies. The placeholders in this project are not live ads.

## Calling setup
`flutter_webrtc` is included, but live calling requires signaling plus STUN/TURN servers.
A production service should handle invitation, ringing, accept/reject, network changes,
permissions, call teardown, and push notifications. The `CallService` intentionally throws
UnimplementedError until that backend exists.

## Termux / Android phone note
You can use Termux to inspect and edit the source code, but building Flutter apps directly
inside Termux on an Android phone is not an officially supported workflow and may fail.
Use a supported computer or a trusted cloud build service for APK/AAB builds.
iOS builds require macOS with Xcode; Termux on Android cannot produce an iPhone app.

## Security
The included Firestore and Storage rules deny all access by default. This is intentional.
Do not publish with open database rules. Add user authentication, chat membership checks,
file ownership checks, moderation, reporting, blocking and abuse protections before launch.

See `docs/PROJECT_STATUS.md` for a precise list of included and unfinished work.
