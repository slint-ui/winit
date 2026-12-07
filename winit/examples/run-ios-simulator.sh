#!/usr/bin/env bash
# Builds a winit example for the iOS Simulator, wraps it in an app bundle, and runs it.
#
# Usage: examples/run-ios-simulator.sh [example] [device]
#
#   example  Name of the example to run (default: dialog).
#   device   Simulator name or UDID (default: the first available iPad). See
#            `xcrun simctl list devices available` for the choices.
#
# Environment:
#   PROFILE   Cargo profile, `debug` or `release` (default: debug).
#   RUST_LOG  Passed to the app (default: info).
#
# Requires macOS with Xcode (for the simulator and `xcrun`) and rustup.

set -euo pipefail

EXAMPLE="${1:-dialog}"
DEVICE="${2:-}"
PROFILE="${PROFILE:-debug}"
export RUST_LOG="${RUST_LOG:-info}"

die() {
    echo "error: $*" >&2
    exit 1
}

[[ "$(uname -s)" == "Darwin" ]] || die "the iOS Simulator is only available on macOS"
command -v xcrun >/dev/null || die "xcrun not found, install Xcode"
xcrun --find simctl >/dev/null 2>&1 || die "simctl not found, install Xcode (not only the Command Line Tools)"
command -v cargo >/dev/null || die "cargo not found"

# Run from the repository root, wherever the script is called from.
cd "$(dirname "${BASH_SOURCE[0]}")/../.."

# The simulator runs binaries of the host architecture.
case "$(uname -m)" in
    arm64) TARGET=aarch64-apple-ios-sim ;;
    x86_64) TARGET=x86_64-apple-ios ;;
    *) die "unsupported host architecture $(uname -m)" ;;
esac

# Bundle identifiers may only contain letters, digits, `-` and `.`.
BUNDLE_ID="org.rust-windowing.winit.${EXAMPLE//_/-}"

echo "==> Installing Rust target $TARGET"
if command -v rustup >/dev/null; then
    rustup target add "$TARGET"
else
    echo "rustup not found, assuming $TARGET is installed"
fi

echo "==> Building example '$EXAMPLE'"
CARGO_ARGS=(--example "$EXAMPLE" --target "$TARGET")
[[ "$PROFILE" == "release" ]] && CARGO_ARGS+=(--release)
cargo build "${CARGO_ARGS[@]}"

BIN="target/$TARGET/$PROFILE/examples/$EXAMPLE"
[[ -f "$BIN" ]] || die "built binary not found at $BIN"

echo "==> Creating app bundle"
# UIKit exits right after launch unless the binary is inside an app bundle with an Info.plist.
APP="target/$TARGET/$PROFILE/examples/$EXAMPLE.app"
rm -rf "$APP"
mkdir -p "$APP"
cp "$BIN" "$APP/$EXAMPLE"
# `UILaunchScreen` makes the app use the full screen instead of a letterboxed compatibility mode,
# and `UIDeviceFamily` (1 = iPhone, 2 = iPad) lets it run natively on both.
cat >"$APP/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleIdentifier</key>
    <string>$BUNDLE_ID</string>
    <key>CFBundleName</key>
    <string>$EXAMPLE</string>
    <key>CFBundleExecutable</key>
    <string>$EXAMPLE</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0</string>
    <key>UILaunchScreen</key>
    <dict/>
    <key>UIDeviceFamily</key>
    <array>
        <integer>1</integer>
        <integer>2</integer>
    </array>
</dict>
</plist>
EOF

# arm64 simulator apps must be signed; an ad-hoc signature is enough.
codesign --force --sign - "$APP"

echo "==> Selecting simulator"
UDID_RE='[0-9A-F]{8}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{12}'
DEVICES="$(xcrun simctl list devices available)"
if [[ -z "$DEVICE" ]]; then
    # Prefer a simulator that is already running, then the first available iPad.
    LINE="$(grep -E "iPad.*\(Booted\)" <<<"$DEVICES" | head -n1 || true)"
    [[ -n "$LINE" ]] || LINE="$(grep -E "^ +iPad" <<<"$DEVICES" | head -n1 || true)"
    [[ -n "$LINE" ]] || die "no iPad simulator found; create one in Xcode or pass a device name"
elif [[ "$DEVICE" =~ ^$UDID_RE$ ]]; then
    LINE="$(grep -F "$DEVICE" <<<"$DEVICES" | head -n1 || true)"
else
    LINE="$(grep -F "    $DEVICE (" <<<"$DEVICES" | head -n1 || true)"
fi
[[ -n "${LINE:-}" ]] || die "simulator '$DEVICE' not found, see \`xcrun simctl list devices available\`"
UDID="$(grep -oE "$UDID_RE" <<<"$LINE" | head -n1)"
NAME="$(sed -E "s/^ +//; s/ \\($UDID_RE\\).*//" <<<"$LINE")"
echo "Using $NAME ($UDID)"

echo "==> Booting simulator"
# Boots the device if needed and waits until it is ready.
xcrun simctl bootstatus "$UDID" -b >/dev/null
open -a Simulator --args -CurrentDeviceUDID "$UDID"

echo "==> Installing and launching $BUNDLE_ID (Ctrl+C to stop)"
xcrun simctl install "$UDID" "$APP"
# `SIMCTL_CHILD_*` variables are passed to the app, without the prefix.
SIMCTL_CHILD_RUST_LOG="$RUST_LOG" \
    xcrun simctl launch --console-pty --terminate-running-process "$UDID" "$BUNDLE_ID"
