# Review a local sticker pack

Use artwork cleared for redistribution. Put up to 50 TGS files in a local source folder. Choose lowercase filenames such as hello.tgs. Run the following from the application root with a destination that does not exist yet.

```sh
python -I -B tool/prepare_stickers.py incoming greetings
python -I -B -m unittest discover -s tool -p test_prepare_stickers.py
```

The output contains Lottie JSON and a review manifest. The importer has no network access requirement and does not install, publish or authorise a pack. The manifest is a review aid. Keep source files and review folders outside bundled assets.

The [Telegram format](https://core.telegram.org/stickers) uses a 512 by 512 canvas, 60 frames per second and at most three seconds. This tool accepts a subset with shape and null layers. It caps compressed bytes at 64 KiB and expanded bytes at 1 MiB per sticker. It rejects duplicate keys, embedded assets, expressions, masks and precompositions. It cannot establish that shapes render correctly or stay within the canvas.

Review the first frame, loop, contrast and reduced-motion fallback on both themes. Confirm rights and accessible names. Add only approved assets to the bundled catalogue and the matching server list. Keep all business, ticket, trade and work conversations free of sticker controls. The server must recognise new keys before the sending client ships.

## Reproduce a reviewed download

Run this from the Flutter checkout with the matching backend catalogue. Write the files outside the application assets.

```sh
python -I -B tool/export_sticker_packs.py ../AZM-backend/assets/chat-stickers.json ../sticker-build
```

Each output is a sequence of complete TGS gzip members in catalogue order. It is a transport object, not an individual animation. The filename includes the first 16 hex digits of its SHA-256. Publish the reviewed object as a raw file under the matching version folder without overwriting older versions. Retrieve its HTTPS URL and compare the full hash and length with the exporter before pinning the versioned path in sticker_delivery.dart.

The app checks the authenticated catalogue before installing. It reads the native cache first and verifies every member against the pinned manifest. A missing or damaged copy can be downloaded without sending session headers. The two original packs remain available offline. These paths are public and must never contain personal media. Deleting a cached object or signing out does not change message history.

New pack IDs still require catalogue and picker changes in a release. Uploading an object alone does not make it trusted or selectable.
