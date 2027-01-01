"""Validate an Apple Silicon simulator build before it becomes a public artifact."""
import json
from pathlib import Path
import plistlib
import subprocess
import sys


def simulator(devices):
    """Choose a fresh iPhone on the newest installed iOS runtime."""
    choices = []
    for runtime, rows in devices.items():
        if ".SimRuntime.iOS-" not in runtime:
            continue
        version = tuple(map(int, runtime.split(".iOS-")[-1].split("-")))
        for device in rows:
            if (device.get("isAvailable") and device["state"] == "Shutdown"
                    and device["name"].startswith("iPhone ")):
                choices.append((version, device["udid"]))
    if not choices:
        raise ValueError("No available shutdown iPhone simulator on this Mac")
    return max(choices)[1]


def validate(app: Path):
    info = plistlib.loads((app / "Info.plist").read_bytes())
    if (info.get("CFBundleIdentifier") != "com.azaman.app"
            or info.get("CFBundleExecutable") != "Runner"
            or info.get("CFBundleSupportedPlatforms") != ["iPhoneSimulator"]):
        raise ValueError("Expected an Azaman iPhone Simulator bundle")
    if any(key in info for key in ("GIDClientID", "GMSApiKey", "GIDServerClientID")):
        raise ValueError("Unexpected Google configuration")
    for child in app.rglob("*"):
        if child.name in {"GoogleService-Info.plist", "embedded.mobileprovision",
                          "Owner.xcconfig", ".env"} or child.suffix in {".p8", ".p12"}:
            raise ValueError("Unexpected credentials or provisioning in the simulator bundle")
    kernel = app / "Frameworks/App.framework/flutter_assets/kernel_blob.bin"
    if not kernel.is_file() or not kernel.stat().st_size:
        raise ValueError("Missing debug Flutter assets")
    binaries = {app / "Runner", app / "Frameworks/Flutter.framework/Flutter",
                app / "Frameworks/App.framework/App"}
    for framework in (app / "Frameworks").glob("*.framework"):
        binaries.add(framework / framework.stem)
    for binary in sorted(binaries):
        subprocess.run(["xcrun", "lipo", str(binary), "-verify_arch", "arm64"], check=True)
    print(f"Checked {len(binaries)} arm64 executables and frameworks.")


if __name__ == "__main__":
    if sys.argv[1] == "--device":
        print(simulator(json.load(sys.stdin)["devices"]))
    else:
        validate(Path(sys.argv[1]))
