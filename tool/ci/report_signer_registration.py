#!/usr/bin/env python3
"""Say whether google-services.json knows the certificate that signed a build.

Google sign-in on Android works only when the signing certificate of the
installed app is registered in Firebase. When it is not, the person picks an
account and nothing happens. The file lists the registered SHA-1 fingerprints,
so a build can say this in its summary before anyone installs it.

This only reports: a fingerprint added in Firebase after the file was
downloaded works but is not listed here. It prints Markdown for the job
summary, and no key material.
"""
from __future__ import annotations

import argparse
import json
from pathlib import Path


def digest(value: object) -> str:
    return str(value or "").replace(":", "").strip().lower()


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--file", default="android/app/google-services.json")
    parser.add_argument("--package", default="com.azaman.app")
    parser.add_argument("--sha1", required=True)
    args = parser.parse_args()

    registered = set()
    for client in json.loads(Path(args.file).read_text(encoding="utf-8")).get("client") or []:
        for oauth in client.get("oauth_client") or []:
            android = oauth.get("android_info") or {}
            if oauth.get("client_type") == 1 and android.get("package_name") == args.package:
                registered.add(digest(android.get("certificate_hash")))
    registered.discard("")

    if digest(args.sha1) in registered:
        print("\n**Google sign-in:** this build's certificate is registered in Firebase.")
        return
    print(
        f"\n**Google sign-in will probably not work in this build.** Its certificate (SHA-1 "
        f"`{args.sha1.strip()}`) is not among the {len(registered)} registered in "
        "google-services.json. Add it in Firebase under Project settings, Your apps, "
        f"{args.package}, then download google-services.json again and replace the "
        "GOOGLE_SERVICES_JSON secret. If it was added after the file was downloaded, "
        "only the file is old."
    )


if __name__ == "__main__":
    main()
