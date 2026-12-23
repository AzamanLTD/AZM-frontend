#!/bin/sh
# Xcode build phase: puts the owner's Firebase configuration into the app.
#
# Input (never committed): ios/Runner/GoogleService-Info.plist, downloaded from
# the Firebase console for the iOS app com.azaman.app in project azaman-app.
#
# It copies that file into the app bundle, then writes the two values Google
# sign-in needs into the BUILT Info.plist (GIDClientID and the reversed client
# id URL scheme), so nothing owner-specific is edited into source files.
#
# Without the file, Debug and Profile builds still compile (with a warning) and
# Release stops. A file for another app or project stops every build. No value
# from the file is ever printed.
set -eu

PLIST_BUDDY="${PLIST_BUDDY:-/usr/libexec/PlistBuddy}"
SOURCE="${SRCROOT}/Runner/GoogleService-Info.plist"
APP_PLIST="${TARGET_BUILD_DIR}/${INFOPLIST_PATH}"
BUNDLED="${TARGET_BUILD_DIR}/${UNLOCALIZED_RESOURCES_FOLDER_PATH}/GoogleService-Info.plist"
EXPECTED_PROJECT="azaman-app"
URL_NAME="google-sign-in"

stop() {
  echo "error: $1" >&2
  exit 1
}

# Fatal for Release only.
incomplete() {
  if [ "${CONFIGURATION}" = "Release" ]; then
    stop "$1"
  fi
  echo "warning: $1"
}

value() {
  "$PLIST_BUDDY" -c "Print :$1" "$SOURCE" 2>/dev/null || true
}

# The Google Maps key arrives as --dart-define=GOOGLE_MAPS_API_KEY=..., the same
# value lib/config.dart reads. Flutter hands defines to Xcode base64 encoded.
"$PLIST_BUDDY" -c "Delete :GMSApiKey" "$APP_PLIST" 2>/dev/null || true
for define in $(printf '%s' "${DART_DEFINES:-}" | tr ',' ' '); do
  decoded="$(printf '%s' "$define" | base64 --decode 2>/dev/null || true)"
  case "$decoded" in
    GOOGLE_MAPS_API_KEY=?*)
      "$PLIST_BUDDY" -c "Add :GMSApiKey string ${decoded#GOOGLE_MAPS_API_KEY=}" "$APP_PLIST"
      ;;
  esac
done

if [ ! -f "$SOURCE" ]; then
  # An incremental build must not keep a configuration that was removed.
  rm -f "$BUNDLED"
  incomplete "ios/Runner/GoogleService-Info.plist is missing, so Firebase sign-in will not work. Download it from the Firebase console for com.azaman.app."
  exit 0
fi

[ "$(value BUNDLE_ID)" = "${PRODUCT_BUNDLE_IDENTIFIER}" ] ||
  stop "GoogleService-Info.plist belongs to a different app: its BUNDLE_ID is not ${PRODUCT_BUNDLE_IDENTIFIER}."
[ "$(value PROJECT_ID)" = "$EXPECTED_PROJECT" ] ||
  stop "GoogleService-Info.plist belongs to a different Firebase project than ${EXPECTED_PROJECT}."
for key in API_KEY GOOGLE_APP_ID GCM_SENDER_ID; do
  [ -n "$(value "$key")" ] || stop "GoogleService-Info.plist has no ${key}. Download it again."
done

cp "$SOURCE" "$BUNDLED"

client_id="$(value CLIENT_ID)"
reversed_id="$(value REVERSED_CLIENT_ID)"
case "$reversed_id" in
  com.googleusercontent.apps.?*) ;;
  *) reversed_id="" ;;
esac
if [ -z "$client_id" ] || [ -z "$reversed_id" ]; then
  incomplete "GoogleService-Info.plist has no iOS OAuth client, so Google sign-in will not work. Enable Google in Firebase Authentication, then download the file again."
  exit 0
fi

# Drop the entry an earlier incremental build added, then append the current one.
index=0
while "$PLIST_BUDDY" -c "Print :CFBundleURLTypes:${index}" "$APP_PLIST" >/dev/null 2>&1; do
  name="$("$PLIST_BUDDY" -c "Print :CFBundleURLTypes:${index}:CFBundleURLName" "$APP_PLIST" 2>/dev/null || true)"
  if [ "$name" = "$URL_NAME" ]; then
    "$PLIST_BUDDY" -c "Delete :CFBundleURLTypes:${index}" "$APP_PLIST"
  else
    index=$((index + 1))
  fi
done

entry=":CFBundleURLTypes:${index}"
"$PLIST_BUDDY" -c "Add ${entry} dict" "$APP_PLIST"
"$PLIST_BUDDY" -c "Add ${entry}:CFBundleURLName string ${URL_NAME}" "$APP_PLIST"
"$PLIST_BUDDY" -c "Add ${entry}:CFBundleURLSchemes array" "$APP_PLIST"
"$PLIST_BUDDY" -c "Add ${entry}:CFBundleURLSchemes:0 string ${reversed_id}" "$APP_PLIST"

"$PLIST_BUDDY" -c "Set :GIDClientID ${client_id}" "$APP_PLIST" 2>/dev/null ||
  "$PLIST_BUDDY" -c "Add :GIDClientID string ${client_id}" "$APP_PLIST"
