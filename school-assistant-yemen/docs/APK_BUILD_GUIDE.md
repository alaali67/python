# Building the Android APK

Package id: `com.schoolassistant.yemen` · label: «مساعد الإدارة المدرسية والمعلم المتميز» · minSdk 23 (Android 6+) · Flutter 3.29.3.

## A. Automatic (recommended, nothing to install)
1. Create a GitHub repository and upload the contents of this ZIP (keep the `.github` folder).
2. Optional: *Settings → Secrets and variables → Actions → Variables* → `API_URL` = your server (e.g. `https://school.example.org`) so the app is pre-configured.
3. *Actions* tab → **Build Android APK & test backend** → *Run workflow* (it also runs on every push).
4. When it finishes (~10 min), open the run → *Artifacts* → download `school-assistant-apk-…` → unzip:
   - `app-release-….apk` — universal (any phone)
   - `app-armeabi-v7a-release-….apk` — smaller, for older/cheap phones
   - `app-arm64-v8a-release-….apk` — modern phones
5. Copy the APK to the phone and install (allow «تثبيت من مصادر غير معروفة»).

Without signing secrets the APK is a **TEST BUILD** signed with the Flutter debug key (installable, not for Play Store).

### Release signing (optional)
```bash
keytool -genkey -v -keystore release.jks -keyalg RSA -keysize 2048 -validity 10000 -alias school
base64 -w0 release.jks   # copy output
```
Add secrets: `ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`, `ANDROID_KEY_PASSWORD`. Keep the keystore safe — losing it prevents future updates.

## B. On your own computer
Install Flutter 3.29.x, Android Studio (SDK), Java 17, then:
```bash
cd mobile_app
bash android_overrides/apply.sh      # generates android/ and applies id, Arabic name, icon, permissions
flutter pub get
flutter analyze
flutter test
flutter build apk --release --dart-define=API_URL=https://school.example.org
# output: build/app/outputs/flutter-apk/app-release.apk
```

## Updates
Every push to the `school-assistant-apk` branch publishes a new numbered release. Installed apps check for it during synchronization, download it in the background and show «تحديث جديد جاهز» with an Install button. All builds are signed with one permanent private key held in the repository's private Actions cache (created on build 4), so each update installs over the previous version.
