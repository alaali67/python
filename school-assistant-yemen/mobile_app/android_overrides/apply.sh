#!/usr/bin/env bash
# Generates the Android platform folder with the installed Flutter version, then applies
# the project's identity: package id, Arabic label, permissions, icon, splash and minSdk.
set -euo pipefail
cd "$(dirname "$0")/.."
if [ ! -d android ]; then
  flutter create --org com.schoolassistant --project-name school_assistant --platforms=android .
  rm -f test/widget_test.dart   # template test references a demo app that does not exist here
fi
cp -r android_overrides/app/src/main/* android/app/src/main/
GRADLE=android/app/build.gradle.kts
[ -f "$GRADLE" ] || GRADLE=android/app/build.gradle
sed -i.bak -E 's/applicationId( =|) "[^"]+"/applicationId\1 "com.schoolassistant.yemen"/' "$GRADLE"
# flutter_secure_storage needs API 23+ (Android 6.0); covers practically all phones in use.
sed -i.bak -E 's/minSdk( =|Version) flutter\.minSdkVersion/minSdk\1 23/' "$GRADLE"
# recent plugin versions request NDK 27; avoids a Gradle mismatch warning
sed -i.bak -E 's/ndkVersion( =|) flutter\.ndkVersion/ndkVersion\1 "27.0.12077973"/' "$GRADLE"
rm -f "$GRADLE.bak"
grep -E "applicationId|minSdk" "$GRADLE"
