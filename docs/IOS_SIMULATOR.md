# Run Azaman in iPhone Simulator

Use an Apple Silicon Mac with Xcode, its command-line tools and an installed iPhone Simulator runtime. This development build runs against an isolated local Azaman API on the Mac at `http://localhost:3000`. It uses the real application and normal sign-in routes. If the API is unavailable, the app can open but network features cannot complete. Use a disposable development account and a local database with live providers disabled.

## Get the app from GitHub

1. Published releases also start this workflow. For a new build, in Actions choose **iOS Simulator** and **Run workflow** on the reviewed branch. Wait for the simulator job to pass.
2. Download **Azaman-Simulator-arm64-<commit>** from that run within three days. Extract the outer GitHub ZIP. Inside is `Azaman-Simulator-arm64.zip`. Keep the inner archive intact until it reaches your Mac so file permissions survive.
3. Open Xcode’s Simulator and boot one iPhone, preferably a fresh simulator so another development installation and its data stay separate. In Terminal, change to the folder containing the inner ZIP and run the following commands.

```sh
open -a Simulator
xcrun simctl list devices booted
work="$(mktemp -d)"
ditto -x -k Azaman-Simulator-arm64.zip "$work"
xcrun simctl install booted "$work/Runner.app"
xcrun simctl launch booted com.azaman.app
```

If several devices are booted, replace `booted` in the install and launch commands with the desired iPhone UDID from the list. After installation the Azaman icon also launches the app. You do not need Flutter, CocoaPods or a connected debugger to install the artifact. The zip contains Flutter and the resolved native runtime dependencies.

## Scope of the check

The workflow builds for the simulator, checks embedded arm64 frameworks and the incoming notification sound, and runs an extracted copy for eight seconds. This verifies installation and early process survival only. Check first paint, offline history and navigation separately. Debug timing is unsuitable for release performance measurements.

No Firebase plist, Google sign-in client, Maps key or distribution credentials are supplied. A missing Firebase warning is expected. The app defers Firebase startup until after first paint and handles initialization failure. Provider-backed sign-in, remote push and live map tiles need separate device testing. Never enter production credentials into this development build.

This artifact cannot be installed on a physical iPhone, uploaded to TestFlight or used as an App Store build.
