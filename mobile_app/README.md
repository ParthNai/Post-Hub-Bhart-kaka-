# panchayat_post

A new Flutter project.

## Getting Started

This project is a starting point for a Flutter application.

A few resources to get you started if this is your first Flutter project:

- [Learn Flutter](https://docs.flutter.dev/get-started/learn-flutter)
- [Write your first Flutter app](https://docs.flutter.dev/get-started/codelab)
- [Flutter learning resources](https://docs.flutter.dev/reference/learning-resources)

For help getting started with Flutter development, view the
[online documentation](https://docs.flutter.dev/), which offers tutorials,
samples, guidance on mobile development, and a full API reference.

## Photo frame background removal

On Android and iOS, photos selected for a festival frame are segmented on-device
with Google ML Kit Selfie Segmentation. The photo is not sent to a background
removal service. Web and desktop builds do not support this ML Kit feature; they
offer the original photo as an explicit fallback.

The first iOS build downloads the three ML Kit model resource bundles from the
upstream release and copies them into the app. An internet connection is
required for that initial build; the downloaded bundles are cached locally and
excluded from version control.

## Screenshot protection

Android enables `FLAG_SECURE` for the whole app, blocking screenshots and screen
recordings and hiding the app preview in the recent-apps switcher. This setting
does not apply to iOS or web; iOS does not provide a supported API to block
screenshots.

## Saving generated posters

Festival posters are rendered from the preview and saved to the device gallery
on Android and iOS. The operating system may ask for photo-library access on
the first save. Web and desktop builds do not support gallery saving.

## Android push notifications

The Android app uses Firebase Cloud Messaging (FCM) directly. Add the
`google-services.json` file for package `com.panchayatpost.panchayat_post` to
`android/app/`; this file is excluded from Git. The app requests Android
notification permission and subscribes opted-in installations to the
`panchayat_post_all` topic. FCM notifications are shown by Android while the
app is in the background and as local notifications while the app is open.
Debug builds also subscribe to `panchayat_post_test`.

The backend sends admin notifications to that topic using the Firebase Admin
SDK. Configure `GOOGLE_APPLICATION_CREDENTIALS` on the backend host to point
to a Firebase service-account JSON file with permission to send FCM messages.
Keep that private key outside the repository and never put it in the Flutter
app or share it in chat. The service-account project must match the Firebase
project used by `google-services.json`.

To test admin sends safely, install a debug build on the test device and set
`FCM_NOTIFICATION_TOPIC=panchayat_post_test` in the development backend's
private `.env` file before restarting it. Leave this variable unset in
production; the default topic broadcasts to all opted-in app installations.
