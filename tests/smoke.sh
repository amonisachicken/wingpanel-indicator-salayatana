#!/usr/bin/env bash
#
# Headless smoke test for the built module and the GTK4 test host:
#   - loads the module through GLib.Module
#   - starts the fake SNI server and the test host on an isolated D-Bus session
#   - waits until the test host auto-opens the fake item's menu
#
set -euo pipefail

ROOT=$(cd "$(dirname "$0")/.." && pwd)
BUILD=${1:-"$ROOT/build"}
BUILD=$(cd "$BUILD" && pwd)

fail() {
    echo "smoke: $*" >&2
    exit 1
}

for tool in Xvfb dbus-run-session python3 timeout; do
    command -v "$tool" >/dev/null 2>&1 || fail "missing $tool"
done

python3 - <<'PY' || fail "python-dbus/python-gobject are required"
import dbus
import gi
PY

[ -f "$BUILD/libsalayatana.so" ] || fail "missing $BUILD/libsalayatana.so"
[ -x "$BUILD/salayatana-module-test" ] || fail "missing salayatana-module-test"
[ -x "$BUILD/salayatana-test-host" ] || fail "missing salayatana-test-host"

TMP=$(mktemp -d)
XVFB_PID=
cleanup() {
    if [ -n "${XVFB_PID:-}" ]; then
        kill "$XVFB_PID" 2>/dev/null || true
        wait "$XVFB_PID" 2>/dev/null || true
    fi
    rm -rf "$TMP"
}
trap cleanup EXIT

DISPLAY_NUM=
for n in $(seq 90 99); do
    if [ ! -e "/tmp/.X11-unix/X$n" ]; then
        DISPLAY_NUM=$n
        break
    fi
done
[ -n "$DISPLAY_NUM" ] || fail "no free X display in :90-:99"

DISPLAY=":$DISPLAY_NUM"
export DISPLAY
Xvfb "$DISPLAY" -screen 0 1280x800x24 -nolisten tcp >"$TMP/xvfb.log" 2>&1 &
XVFB_PID=$!

for _ in $(seq 1 50); do
    [ -S "/tmp/.X11-unix/X$DISPLAY_NUM" ] && break
    sleep 0.1
done
[ -S "/tmp/.X11-unix/X$DISPLAY_NUM" ] || {
    cat "$TMP/xvfb.log" >&2 || true
    fail "Xvfb did not start"
}

echo "smoke: module loader"
(cd "$BUILD" && GDK_BACKEND=x11 ./salayatana-module-test ./libsalayatana.so)

cat >"$TMP/inner.sh" <<'SH'
set -euo pipefail

SALAYATANA_AUTO_OPEN=1 \
SALAYATANA_AUTO_OPEN_MATCH=salayatana-test \
SALAYATANA_AUTO_CLICK=Submenu \
    "$BUILD/salayatana-test-host" \
    >"$TMP/host.log" 2>&1 &
HOST_PID=$!

SALAYATANA_FAKE_DYNAMIC_SUBMENU=1 \
    python3 -u "$ROOT/tests/fake-sni.py" \
    >"$TMP/fake.log" 2>&1 &
FAKE_PID=$!

cleanup_inner() {
    kill "$HOST_PID" "$FAKE_PID" 2>/dev/null || true
    wait "$HOST_PID" "$FAKE_PID" 2>/dev/null || true
}
trap cleanup_inner EXIT

for _ in $(seq 1 40); do
    if grep -q "auto-click Submenu ->" "$TMP/host.log" 2>/dev/null; then
        break
    fi
    sleep 0.25
done

if ! grep -q "registered" "$TMP/fake.log" 2>/dev/null; then
    echo "smoke: fake SNI did not register" >&2
    cat "$TMP/fake.log" >&2 || true
    exit 1
fi

if ! grep -q "popped salayatana-slot-" "$TMP/host.log" 2>/dev/null; then
    echo "smoke: test host did not open the menu" >&2
    cat "$TMP/host.log" >&2 || true
    exit 1
fi

if ! grep -q "auto-click Submenu ->" "$TMP/host.log" 2>/dev/null; then
    echo "smoke: test host did not reach the submenu" >&2
    cat "$TMP/host.log" >&2 || true
    exit 1
fi

if grep -qE "auto-click Submenu -> (\(nil\)|0x0|nil)" "$TMP/host.log" 2>/dev/null; then
    echo "smoke: submenu button was not found" >&2
    cat "$TMP/host.log" >&2 || true
    exit 1
fi

echo "smoke: test host opened the fake item and submenu"
SH

echo "smoke: fake SNI + test host"
timeout 25 dbus-run-session -- env \
    DISPLAY="$DISPLAY" \
    GDK_BACKEND=x11 \
    BUILD="$BUILD" \
    ROOT="$ROOT" \
    TMP="$TMP" \
    bash "$TMP/inner.sh"

echo "smoke: OK"
