#!/usr/bin/env bash
# Run only on a dedicated, disposable arm64 Android test device. Never uninstall.
set -euo pipefail
if [[ $# != 3 ]]; then
  echo "Usage: $0 ADB_SERIAL previous.apk candidate.apk (clean test device only)" >&2
  exit 2
fi
serial=$1
old=$2
new=$3
package=de.akaflieg_freiburg.enroute.niederberg
adb_cmd=(adb -s "$serial")
"${adb_cmd[@]}" get-state
if "${adb_cmd[@]}" shell pm path "$package" | grep -q '^package:'; then
  echo "Refusing: test package is already installed. Use a disposable clean test device." >&2
  exit 1
fi
script_dir=$(cd "$(dirname "$0")" && pwd)
old_info=$(python3 "$script_dir/android_update.py" inspect "$old")
new_info=$(python3 "$script_dir/android_update.py" inspect "$new")
cert=$(jq -r .signerSha256 <<< "$old_info")
code=$(jq -r .versionCode <<< "$new_info")
python3 "$script_dir/android_update.py" check "$new" --previous "$old" --cert "$cert" --code "$code"
"${adb_cmd[@]}" install "$old"
marker="enroute-update-test-$(date +%s)"
"${adb_cmd[@]}" shell "run-as $package sh -c 'echo $marker > files-update-test-marker'"
"${adb_cmd[@]}" install -r "$new"
actual=$("${adb_cmd[@]}" shell "run-as $package cat files-update-test-marker" | tr -d '\r')
[[ "$actual" == "$marker" ]] || { echo "App-private storage did not survive update." >&2; exit 1; }
"${adb_cmd[@]}" shell "run-as $package rm files-update-test-marker"
echo "In-place update and private data retention passed; app left installed for UI checks."
