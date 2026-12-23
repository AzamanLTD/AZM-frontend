"""Check local mobile release inputs without connecting to any service."""
import os
from pathlib import Path
import plistlib
import re
import subprocess
import sys


def problems(root, env):
    if env.get("ENV") != "prod":
        yield "Set ENV=prod for the release build."
    host = env.get("API_HOST", "")
    if not re.fullmatch(r"([a-zA-Z0-9-]+\.)+[a-zA-Z]{2,}", host):
        yield "Specify the confirmed API_HOST hostname without a port or scheme."
    if env.get("API_SCHEME", "https") != "https":
        yield "Use HTTPS for release."
    if env.get("DEMO_MODE", "false").lower() != "false":
        yield "Demo builds are for local testing only."
    client = env.get("GOOGLE_SERVER_CLIENT_ID", "")
    if not client.endswith(".apps.googleusercontent.com"):
        yield "Supply the Google web client ID."
    android = root / "android/app/google-services.json"
    if not android.is_file():
        yield "Missing android/app/google-services.json."
    elif subprocess.run([
        sys.executable, str(Path(__file__).with_name("validate_google_services.py")),
        "--file", str(android), "--project", "azaman-app", "--package", "com.azaman.app",
        "--server-client-id", client, "--label", "release",
    ], capture_output=True).returncode:
        yield "Android Firebase configuration does not match this app and client."
    if not (root / "android/key.properties").is_file():
        yield "Missing Android release signing properties."
    owner = root / "ios/Flutter/Owner.xcconfig"
    if not owner.is_file() or not re.search(
        r"^\s*DEVELOPMENT_TEAM\s*=\s*[A-Z0-9]{10}\s*$", owner.read_text(encoding="utf-8"), re.M
    ):
        yield "Configure DEVELOPMENT_TEAM in ios/Flutter/Owner.xcconfig."
    try:
        ios = plistlib.loads((root / "ios/Runner/GoogleService-Info.plist").read_bytes())
    except (OSError, ValueError, plistlib.InvalidFileException):
        ios = {}
    if (not isinstance(ios, dict) or ios.get("PROJECT_ID") != "azaman-app"
            or ios.get("BUNDLE_ID") != "com.azaman.app"
            or not ios.get("CLIENT_ID") or not ios.get("REVERSED_CLIENT_ID")):
        yield "Supply the iOS Firebase plist with matching project, app and OAuth client."


if __name__ == "__main__":
    issues = list(problems(Path(__file__).resolve().parents[2], os.environ))
    for issue in issues:
        print(issue)
    if not issues:
        print("Local inputs present. Pass matching build defines and verify both providers on devices.")
    sys.exit(bool(issues))
