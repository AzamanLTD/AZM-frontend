# Mobile sign-in checks

Use the same Firebase project for the app and the Render service. The current mobile identity is com.azaman.app in azaman-app. The owner controls all release configuration and deployment.

## Offline checks

From the Flutter checkout, run `python tool/ci/check_release_inputs.py` with the intended ENV, API_HOST and GOOGLE_SERVER_CLIENT_ID in the shell environment. This reads local metadata and makes no network requests. It checks both mobile targets together. A pass cannot prove a signing key, provider, callback or live backend works.

Flutter does not inherit these values as compile-time configuration. Pass the same values as Dart defines for an owner-controlled build. Use ENV=prod, API_HOST set to the confirmed Render hostname without a scheme, port or path, and GOOGLE_SERVER_CLIENT_ID set to the Google web OAuth client linked to the Android app. HTTPS is the production default. Leave DEMO_MODE off. The mobile and web portal repositories currently contain different fallback Render hosts. Confirm the actual service in Render before using either. A CI artifact built with placeholder Firebase files or development defines cannot verify sign-in.

Keep the real Android google-services.json, signing properties, iOS GoogleService-Info.plist and Owner.xcconfig outside version control. Register the Android signing fingerprints for the actual distribution build. Enable Apple sign-in on the iOS App ID and refresh the provisioning profile. For Apple on Android, configure the Apple Services ID, key and Firebase redirect URL in the provider settings. Enable both Google and Apple in Firebase. Web builds additionally need FIREBASE_PROJECT_ID, FIREBASE_API_KEY, FIREBASE_WEB_APP_ID, FIREBASE_MESSAGING_SENDER_ID and optionally FIREBASE_AUTH_DOMAIN. Authorise the intended web domain.

On Render, the owner should confirm FIREBASE_PROJECT_ID and the backend-only FIREBASE_SERVICE_ACCOUNT belong to the same project. The server needs access to verify revocation with Firebase Admin. Never place service account material in the app or in a build define.

## Device acceptance

1. On fresh installs, check the tour, then select a different card on Welcome. Cancel sign-in and verify the saved choice is unchanged.
2. Complete sign-in and check the same card on Home and after a cold start. Check that the wallet material stayed the same.
3. Test a new Google account and an Apple private-relay account. Change the display name in Settings and verify it survives sign-out and sign-in.
4. With a controlled legacy account, check that linking requires both the verified provider address and the existing password. If two-factor authentication is enabled, a fresh authenticator code or a backup code is also required. A different relay address cannot prove ownership of that account.
5. Test a revoked session, an unavailable backend, an expired code and provider cancellation. None should silently enter Demo. Check that manual Demo still opens and that signing out returns to Welcome.
6. Test the account deletion confirmation with a test identity on an isolated environment. Require a fresh sign-in from the linked provider. Check Apple token revocation separately before submission.
