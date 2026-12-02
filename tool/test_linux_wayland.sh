#!/usr/bin/env bash
set -euo pipefail

# Nest Weston in Xvfb to capture the composited output and inject pointer input.
if [[ ${1:-} != --inside-xvfb ]]; then
  exec xvfb-run -a -s '-screen 0 800x600x24' dbus-run-session -- \
    bash "$0" --inside-xvfb
fi

runtime_dir=$(mktemp -d)
export XDG_RUNTIME_DIR="$runtime_dir" WAYLAND_DISPLAY=webview-all-test
weston --backend=x11-backend.so --shell=kiosk-shell.so --renderer=pixman \
  --width=800 --height=600 --no-config --idle-time=0 \
  --socket="$WAYLAND_DISPLAY" >"$runtime_dir/weston.log" 2>&1 &
weston_pid=$!

cleanup() {
  local status=$?
  kill "$weston_pid" 2>/dev/null || true
  wait "$weston_pid" 2>/dev/null || true
  if (( status != 0 )); then
    cat "$runtime_dir/weston.log" >&2
  fi
  rm -rf -- "$runtime_dir"
}
trap cleanup EXIT

for ((attempt = 0; attempt < 100; attempt++)); do
  [[ -S "$runtime_dir/$WAYLAND_DISPLAY" ]] && break
  kill -0 "$weston_pid"
  sleep 0.1
done
if [[ ! -S "$runtime_dir/$WAYLAND_DISPLAY" ]]; then
  echo 'Weston did not create its Wayland socket.' >&2
  exit 1
fi

cd "$(dirname "$0")/../examples/platform"
flutter_log="$runtime_dir/flutter.log"
if ! GDK_BACKEND=wayland LIBGL_ALWAYS_SOFTWARE=1 \
  flutter --verbose test integration_test/webview_linux_wayland_test.dart \
    -d linux --reporter expanded >"$flutter_log" 2>&1; then
  tail -n 150 "$flutter_log"
  exit 1
fi
grep -F 'All tests passed!' "$flutter_log"
