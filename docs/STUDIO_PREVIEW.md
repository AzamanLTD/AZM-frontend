# Local storefront preview

Run the following commands from the frontend root after preparing the app’s normal dependencies. The generated web output replaces the local build/web directory. Keep any other build in its own output directory.

```sh
flutter test test/storefront/studio_canvas_test.dart
flutter build web --target tool/studio_preview.dart --base-href /studio-flutter/ --pwa-strategy=none --no-web-resources-cdn
```

The target is a dedicated local frame for Experience Studio. It starts neither the application shell nor its authentication flow. The frame can display Shop and Eat drafts using the same templates and component renderer as the app. It accepts a version 1 catalogue from a loopback parent on the same origin. It sends readiness and rendering status back to that window. It cannot publish a draft or create an order.

Use the companion business portal’s docs/studio-flutter-preview.md to run the browser test against this build without a server. For manual testing, copy the build output into the portal’s ignored studio-flutter directory and enable its local development flag. Do not deploy this output as the mobile app or include it in a portal production build.
