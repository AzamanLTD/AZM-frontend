# lib/visual

Building blocks for the visual systems in the plan (parts U.1 and U.4). Nothing
here is wired into an existing screen yet.

## The three-tier rule

Every visual effect must exist in all three versions before its pull request
can merge, and each version needs a test.

| Tier | Gets |
|---|---|
| Full | One Sun with tilt, every shader, Rive everywhere |
| Lite | Fixed light, pre-lit images, Rive only for signature moments |
| Still | Still frames, crossfades, no parallax |

Reduced motion (OS setting, or the Settings override in `AzSensory`) always
gives Still, even if the user picked Full in Appearance.

## Files

- `az_tier.dart` - `AzTier`, `resolveAzTier` (pure), `AzTierBuilder`, `azTierOf`.
  Full is the default until the member picks another level. The opening reads
  the saved level before the first frame, including Lite and Auto. Default Full
  leaves the reduced-motion preference unset. Each launch measures its own
  frames after Home settles. Late frames on two consecutive launches store
  Lite as a recommendation (`azaman_visual_tier_frames`). Only Auto follows
  that recommendation. The user override is stored in
  `azaman_visual_tier_override` (`auto|full|lite|still`). Battery saver cannot be
  read without native code, so `azLowPowerProvider` is false until a follow-up
  overrides it. How the first pages treat a phone that asks for less movement:
  `lib/theme/az_opening.dart`.
- `az_light.dart` - `lightForTime(utcNow, {harmattan})` gives the light for
  Accra time (UTC+0). `AzLightBuilder` supplies the light and tier. Tilt (from
  `sensors_plus`, BSD-3-Clause) is limited to +-8 degrees, low-pass filtered,
  and the accelerometer is only listened to while a Full-tier builder is
  mounted. The Harmattan flag is `azHarmattanProvider` (server-driven later).
- `az_haptics.dart` - `AzHaptics.play(AzMaterial, AzTouch)`. Built on
  `AzamanHaptics`, so the global haptics switch applies. Built-in
  `HapticFeedback` only. Custom waveforms (.ahap, `VibrationEffect`) are a
  follow-up because they need native code.
- `az_lit_image.dart` and `shaders/az_lit.frag` - `AzLitImage(albedo:, normal:,
  ao:)`. Normal is RGB 0..1 camera space, +Y up; AO is a greyscale image.
  Full uses the shader, Lite shows the albedo with one baked multiply, Still
  shows the plain albedo. If the shader or a map fails to load it shows the
  Lite look.

## Usage

```dart
AzLightBuilder(
  builder: (context, light, tier) => AzLitImage(
    albedo: const AssetImage('assets/x_albedo.png'),
    normal: const AssetImage('assets/x_normal.png'),
    ao: const AssetImage('assets/x_ao.png'),
    light: light,
    width: 160,
    height: 160,
  ),
);

AzHaptics.play(AzMaterial.leather, AzTouch.press);
```

Call `ref.read(azTierControllerProvider)` once early (for example in the app
shell) so the stored choice is read at launch, not on first use.
