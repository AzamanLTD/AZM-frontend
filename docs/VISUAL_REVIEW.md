# Public tour — visual review

Five pages, each in both appearances, rendered on the Linux CI runner by
`test/captures/onboarding_capture_test.dart` at 390x844 @3x with the Blue card,
plus one frame from the middle of a page turn. These are the images the app
actually draws; they are not mockups. Every illustration is painted in code
(`lib/screens/intro/intro_art.dart`) from the card palette and the page's upper
tone, so it follows light and dark and the member's card.

Layout, on every page: the scene on the upper tone (white in light, black in
dark) with that page's doodles thinning out before the lower tone; the words,
page dots and the button on the lower tone, which follows the card colour.

| Page | Light | Dark |
|---|---|---|
| 1. Your money, your people | ![](screenshots/onboarding/page_1_light.png) | ![](screenshots/onboarding/page_1_dark.png) |
| 2. Pay anyone in cedi | ![](screenshots/onboarding/page_2_light.png) | ![](screenshots/onboarding/page_2_dark.png) |
| 3. Eat, Shop, Stay, Ride, Fuel | ![](screenshots/onboarding/page_3_light.png) | ![](screenshots/onboarding/page_3_dark.png) |
| 4. Save together | ![](screenshots/onboarding/page_4_light.png) | ![](screenshots/onboarding/page_4_dark.png) |
| 5. Safe by design | ![](screenshots/onboarding/page_5_light.png) | ![](screenshots/onboarding/page_5_dark.png) |
| Page turn, 1 to 2 | ![](screenshots/onboarding/turn_1_to_2_light.png) | ![](screenshots/onboarding/turn_1_to_2_dark.png) |

## What each scene does

1. Two chat bubbles arrive; the member's reply grows into a GH₵ 50.00 transfer
   card with a squircle avatar.
2. GH₵ 20.00 leaves one phone and travels along a dashed curve to the other.
   The receiver reads "Sending" first; the tick is drawn only once it reads
   "Confirmed".
3. The five verticals flip past in the crate (`AzCrate`), each with its own
   drawing: plate, bag, key, coach, pump. Eat, Shop, Stay and Ride keep the
   fixed category colours; Fuel takes the plum palette.
4. A six-member Susu circle fills slice by slice; the progress ring and the pot
   in the middle (a real sum of the paid slices) follow it.
5. A shield draws its outline, fills, then an ID card and a padlock settle
   inside it.

Under reduced motion every scene is shown at rest, nothing moves, and a page
change is a short plain fade.

## How to regenerate deliberately

Captures are rendered on Linux, never committed from a developer machine:

```bash
AZ_CAPTURE=1 flutter test test/captures/onboarding_capture_test.dart --update-goldens
git status docs/screenshots/onboarding
```
