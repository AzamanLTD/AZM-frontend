# Azaman launch animation

This Rive CLI project contains the Azaman mark and wordmark as editable Rive
vector shapes. The transparent artboard leaves the light or dark background to
the app. The source SVG used for the initial conversion is kept in the parent
`rive/azaman-composition.svg` file.

Preview and validate from the Flutter repo root:

```powershell
rive rive/azaman-launch --verify
rive inspect rive/azaman-launch --summary
rive rive/azaman-launch --screenshot --advance=140
```

The splash currently plays the supplied theme-specific clips for the full
liquid-glass effect. The Rive component is a centered, editable vector
sequence and is available at
`assets/experience/launch/azaman-intro.riv`. Its source remains editable here.
Rive's current plan added a Rive splash watermark to the exported file, so the
app keeps using the clean theme-specific clips until an unwatermarked export
is available.

```powershell
rive rive/azaman-launch --publish --output-dir=build/rive-export
Copy-Item rive/azaman-launch/build/rive-export/azaman-intro.riv assets/experience/launch/azaman-intro.riv
```

Edit `scene.rml` directly. Do not regenerate it from the SVG after making Rive
edits; `rive svg` overwrites the converted scene.
