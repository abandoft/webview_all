#!/usr/bin/env bash
set -euo pipefail

device=emulator-5554
if flutter drive --no-pub \
    --driver=test_driver/integration_test.dart \
    --target=integration_test/webview_android_test.dart \
    --use-application-binary=build/app/outputs/flutter-apk/app-debug.apk \
    -d "$device" --timeout=1200; then
  exit 0
else
  test_status=$?
fi

# The emulator action stops the device as soon as this script exits.
diagnostics="${RUNNER_TEMP:-${TMPDIR:-/tmp}}/android-integration-diagnostics"
if mkdir -p "$diagnostics"; then
  timeout --kill-after=2s 10s adb -s "$device" logcat -d -v threadtime -t 1000 \
    > "$diagnostics/logcat.txt" 2>&1 || true
  timeout --kill-after=2s 10s adb -s "$device" shell dumpsys activity exit-info \
    com.abandoft.webviewall.platformexample > "$diagnostics/process-exits.txt" 2>&1 || true
fi
exit "$test_status"
