# Examples

Most examples run on desktop with `cargo run --example <name>`. The sections below cover
platforms that need extra steps.

## Running the `dialog` example on iOS

UIKit apps can't be started with `cargo run`. The binary has to be inside an app bundle (a
`.app` directory with an `Info.plist`), otherwise UIKit exits right after launch. No extra
harness or Xcode project is needed: a small bundle that you make by hand is enough for the
simulator. You need macOS with Xcode installed (for the simulator and `xcrun`).

On iOS, open dialogs by tapping: the upper half of a window opens a modal dialog, the lower half
a non-modal one. Each new dialog opens on top of the last one. To close a dialog, swipe it down.
The `N`, `M` and `D` keys used on desktop don't work on iOS, because winit reports every key there
as `PhysicalKey::Unidentified`.

### iOS Simulator

The script `run-ios-simulator.sh` in this folder does all the steps below: it installs the Rust
target, builds the example, creates and signs the app bundle, boots a simulator, and installs and
launches the app.

```sh
examples/run-ios-simulator.sh                           # `dialog` on the first available iPad
examples/run-ios-simulator.sh dialog "iPhone 16 Pro"    # another example or device
PROFILE=release examples/run-ios-simulator.sh           # release build
```

Pass a device name or UDID from `xcrun simctl list devices available`. Stop the app with Ctrl+C.

The manual steps, if you want to do them by hand:

```sh
# 1. Install the simulator target (use x86_64-apple-ios on Intel Macs).
rustup target add aarch64-apple-ios-sim

# 2. Build the example.
cargo build --example dialog --target aarch64-apple-ios-sim

# 3. Wrap the binary in a minimal app bundle.
APP=target/aarch64-apple-ios-sim/debug/examples/dialog.app
mkdir -p "$APP"
cp target/aarch64-apple-ios-sim/debug/examples/dialog "$APP/dialog"
cat > "$APP/Info.plist" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleIdentifier</key>
    <string>org.rust-windowing.winit.dialog</string>
    <key>CFBundleName</key>
    <string>dialog</string>
    <key>CFBundleExecutable</key>
    <string>dialog</string>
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

# 4. Ad-hoc sign it (arm64 simulator apps must be signed, any signature works).
codesign --force --sign - "$APP"

# 5. Boot a simulator, then install and launch the app.
#    Use an iPad to see dialogs as centered form sheets, an iPhone to see them as sheets.
xcrun simctl boot "iPad Air 11-inch (M2)"   # pick one from `xcrun simctl list devices`
open -a Simulator
xcrun simctl install booted "$APP"
SIMCTL_CHILD_RUST_LOG=info xcrun simctl launch --console-pty \
    --terminate-running-process booted org.rust-windowing.winit.dialog
```

`--console-pty` shows the app's output in your terminal. Environment variables reach the app only
with the `SIMCTL_CHILD_` prefix, which `simctl` strips.
`UILaunchScreen` is needed for the app to use the full screen instead of a letterboxed
compatibility mode, and `UIDeviceFamily` (1 = iPhone, 2 = iPad) lets it run natively on both.

To rebuild and rerun, repeat steps 2–5 (you can skip `boot` and `open` while the
simulator is running).

### Mac Catalyst

Mac Catalyst runs the UIKit app directly on macOS, which is quicker to iterate on. Dialogs look
like they do on iPad. With [`cargo-bundle`](https://github.com/burtonageo/cargo-bundle):

```sh
cargo install cargo-bundle
cargo +nightly bundle --format=ios --target=aarch64-apple-ios-macabi --example=dialog
./target/aarch64-apple-ios-macabi/debug/examples/bundle/ios/winit.app/dialog
```

### Real device

A device needs a properly signed app with a provisioning profile, which means going through
Xcode (or a tool that drives it, like `cargo-dinghy`, `cargo-mobile2` or `cargo-xcode`). See the
"Introduction to building an app" section in the `winit-uikit` crate docs
(`winit-uikit/src/lib.rs`).

### What to check

- Tapping the parent and the dialogs sends touch events to the right `WindowId`.
- A modal dialog dims and blocks its parent. A non-modal one leaves the parent usable (iOS 16+).
- Swiping a dialog down sends `CloseRequested` instead of closing it. The example then drops the
  dialog, which closes it and sends `Destroyed`.
- Closing a dialog that has other dialogs on top of it sends `Destroyed` to each of them.
