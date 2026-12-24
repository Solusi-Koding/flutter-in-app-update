# in_app_update_all example

1. Build a newer version and its manifest:

   ```sh
   flutter build apk --release --build-name 1.1.0 --build-number 2
   mkdir -p /tmp/updates && cp build/app/outputs/flutter-apk/app-release.apk /tmp/updates/
   dart run in_app_update_all:manifest --version 1.1.0+2 --out /tmp/updates/update.json /tmp/updates/app-release.apk
   ```

2. Serve it: `cd /tmp/updates && python3 -m http.server 8099`
3. Run the older version on an Android emulator: `flutter run --release`
