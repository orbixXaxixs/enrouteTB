#!/usr/bin/env bash
# Start a real, disposable Android AVD; propagate failures instead of waiting
# five minutes for adb when the emulator has already terminated.
set -euo pipefail

RESULTS="${1:-emulator-results}"
mkdir -p "$RESULTS"
RESULTS="$(realpath "$RESULTS")"
SDK="${ANDROID_SDK_ROOT:-${ANDROID_HOME:?Android SDK missing}}"
export ANDROID_HOME="$SDK" ANDROID_SDK_ROOT="$SDK"
SDKMANAGER="$SDK/cmdline-tools/latest/bin/sdkmanager"
AVDMANAGER="$SDK/cmdline-tools/latest/bin/avdmanager"
EMU="$SDK/emulator/emulator"

sudo apt-get update
sudo apt-get install -y tesseract-ocr tesseract-ocr-deu imagemagick
tesseract --list-langs
test -c /dev/kvm
sudo chmod 666 /dev/kvm
"$SDKMANAGER" "platform-tools" "emulator" "platforms;android-36" "build-tools;36.0.0" "system-images;android-36;google_apis;x86_64"
export PATH="$SDK/platform-tools:$SDK/emulator:$PATH"
echo "$SDK/platform-tools" >> "$GITHUB_PATH"
echo "$SDK/emulator" >> "$GITHUB_PATH"
test -x "$SDK/platform-tools/adb"
adb version
adb start-server
"$EMU" -accel-check

# Both Java avdmanager and the native emulator must use the exact same
# absolute directory, regardless of the hosted runner's existing defaults.
export ANDROID_SDK_HOME="$RUNNER_TEMP/nbg-android-home"
export ANDROID_USER_HOME="$ANDROID_SDK_HOME/.android"
export ANDROID_EMULATOR_HOME="$ANDROID_USER_HOME"
export ANDROID_AVD_HOME="$ANDROID_EMULATOR_HOME/avd"
export ANDROID_SERIAL=emulator-5554
mkdir -p "$ANDROID_AVD_HOME"
for variable in ANDROID_HOME ANDROID_SDK_ROOT ANDROID_SDK_HOME ANDROID_USER_HOME ANDROID_EMULATOR_HOME ANDROID_AVD_HOME ANDROID_SERIAL; do
  printf '%s=%s\n' "$variable" "${!variable}" >> "$GITHUB_ENV"
done
AVD_NAME=nbg_smoke
AVD_PATH="$ANDROID_AVD_HOME/$AVD_NAME.avd"
{
  printf 'SDK=%s\nAVD_HOME=%s\nAVD_PATH=%s\n' "$SDK" "$ANDROID_AVD_HOME" "$AVD_PATH"
  # Use a named stock phone hardware profile instead of an interactive custom one.
  "$AVDMANAGER" list device
} > "$RESULTS/avd-configuration.log" 2>&1
DEVICE=""
for profile in pixel_6 pixel_7 pixel_5 pixel_4 pixel_3 pixel_2 pixel; do
  if grep -Fq "\"$profile\"" "$RESULTS/avd-configuration.log"; then DEVICE="$profile"; break; fi
done
if [[ -z "$DEVICE" ]]; then
  echo "::error::No supported stock Pixel phone hardware profile found"
  tail -80 "$RESULTS/avd-configuration.log"
  exit 1
fi
echo "Selected hardware profile: $DEVICE"
printf 'no\n' | timeout 120 "$AVDMANAGER" create avd --force --name "$AVD_NAME" \
  --package "system-images;android-36;google_apis;x86_64" --device "$DEVICE" --path "$AVD_PATH" \
  2>&1 | tee "$RESULTS/avd-create.log"

# Confirm the device actually exists and is visible to the native emulator.
# A successful avdmanager exit code alone is not sufficient.
if [[ ! -s "$AVD_PATH/config.ini" || ! -s "$ANDROID_AVD_HOME/$AVD_NAME.ini" ]]; then
  echo "::error::avdmanager did not create both expected AVD files"
  find "$ANDROID_USER_HOME" "$HOME/.android" -maxdepth 3 -type f -name "$AVD_NAME.ini" -print 2>/dev/null || true
  exit 1
fi
"$EMU" -list-avds | tee "$RESULTS/avd-list.log"
grep -Fx "$AVD_NAME" "$RESULTS/avd-list.log"
grep -Fx "path=$AVD_PATH" "$ANDROID_AVD_HOME/$AVD_NAME.ini"

# Keep the emulator alive for the next Actions step; use one known device.
nohup "$EMU" -avd "$AVD_NAME" -port 5554 -no-window -no-audio -no-snapshot -wipe-data \
  -gpu swangle -feature -Vulkan -no-boot-anim -camera-back none -camera-front none -accel on \
  -memory 3072 -cores 2 > "$RESULTS/emulator-startup.log" 2>&1 </dev/null &
EMU_PID=$!
echo "$EMU_PID" > "$RESULTS/emulator.pid"
deadline=$((SECONDS + 420))
booted=false
while (( SECONDS < deadline )); do
  if ! kill -0 "$EMU_PID" 2>/dev/null; then
    echo "::error::Android emulator terminated before boot"
    tail -100 "$RESULTS/emulator-startup.log"
    exit 1
  fi
  if [[ "$(timeout 10 adb get-state 2>/dev/null || true)" == device ]]; then
    if [[ "$(timeout 10 adb shell getprop sys.boot_completed 2>/dev/null | tr -d '\r' || true)" == 1 ]]; then
      booted=true
      break
    fi
  fi
  sleep 3
done
if [[ "$booted" != true ]]; then
  echo "::error::Android boot timeout"
  adb devices -l || true
  tail -100 "$RESULTS/emulator-startup.log"
  exit 1
fi

adb shell input keyevent 82
adb shell wm size 1080x1920
adb shell wm density 420
adb shell settings put global window_animation_scale 0
adb shell settings put global transition_animation_scale 0
adb shell settings put global animator_duration_scale 0
adb devices -l
adb shell wm size
echo "Android AVD booted successfully"

# UIAutomator alone does not keep Android accessibility enabled while Qt starts.
# Install an isolated, no-network test service BEFORE the application launches.
# Its signing key is disposable and never included in the artifacts.
helper=$(mktemp -d "$RUNNER_TEMP/nbg-a11y.XXXXXX")
trap 'rm -rf "$helper"' EXIT
tools="$SDK/build-tools/36.0.0"
jar="$SDK/platforms/android-36/android.jar"
mkdir -p "$helper/src/qa/nbg/accessibility" "$helper/res/xml" "$helper/classes" "$helper/dex"
cat > "$helper/AndroidManifest.xml" <<'XML'
<manifest xmlns:android="http://schemas.android.com/apk/res/android" package="qa.nbg.accessibility">
  <uses-sdk android:minSdkVersion="23" android:targetSdkVersion="36"/>
  <application android:label="NBG CI accessibility probe" android:allowBackup="false">
    <service android:name=".Probe" android:permission="android.permission.BIND_ACCESSIBILITY_SERVICE" android:exported="true">
      <intent-filter><action android:name="android.accessibilityservice.AccessibilityService"/></intent-filter>
      <meta-data android:name="android.accessibilityservice" android:resource="@xml/probe"/>
    </service>
  </application>
</manifest>
XML
cat > "$helper/res/xml/probe.xml" <<'XML'
<accessibility-service xmlns:android="http://schemas.android.com/apk/res/android"
  android:accessibilityEventTypes="typeWindowStateChanged|typeWindowContentChanged"
  android:accessibilityFeedbackType="feedbackGeneric"
  android:canRetrieveWindowContent="true"
  android:notificationTimeout="100"/>
XML
cat > "$helper/src/qa/nbg/accessibility/Probe.java" <<'JAVA'
package qa.nbg.accessibility;
public final class Probe extends android.accessibilityservice.AccessibilityService {
  @Override public void onAccessibilityEvent(android.view.accessibility.AccessibilityEvent event) {}
  @Override public void onInterrupt() {}
  @Override protected void onServiceConnected() {
    super.onServiceConnected();
    android.util.Log.i("NBG-CI-A11Y", "Probe connected");
  }
}
JAVA
javac -source 8 -target 8 -classpath "$jar" -d "$helper/classes" "$helper/src/qa/nbg/accessibility/Probe.java"
"$tools/d8" --min-api 23 --lib "$jar" --output "$helper/dex" "$helper/classes/qa/nbg/accessibility/Probe.class"
"$tools/aapt" package -f -M "$helper/AndroidManifest.xml" -S "$helper/res" -I "$jar" -F "$helper/unsigned.apk"
(cd "$helper/dex" && "$tools/aapt" add "$helper/unsigned.apk" classes.dex)
"$tools/zipalign" -f 4 "$helper/unsigned.apk" "$helper/aligned.apk"
keytool -genkeypair -keystore "$helper/key.jks" -storepass android -keypass android -alias ci -keyalg RSA -keysize 2048 -validity 2 -dname CN=NBG-CI >/dev/null 2>&1
"$tools/apksigner" sign --ks "$helper/key.jks" --ks-pass pass:android --key-pass pass:android --out "$helper/probe.apk" "$helper/aligned.apk"
adb install -r "$helper/probe.apk"
adb shell settings put secure enabled_accessibility_services qa.nbg.accessibility/.Probe
adb shell settings put secure accessibility_enabled 1
connected=false
for attempt in $(seq 1 30); do
  if adb logcat -d -s NBG-CI-A11Y:I '*:S' | grep -q 'Probe connected'; then connected=true; break; fi
  sleep 1
done
if [[ "$connected" != true ]]; then
  adb shell dumpsys accessibility > "$RESULTS/accessibility-state.log"
  echo "::error::CI accessibility service failed to connect"
  exit 1
fi
echo "CI accessibility service connected"
