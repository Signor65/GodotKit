# Google Play readiness

Facts below were checked in December 2026. Requirements change, so confirm dates and numbers on the linked pages before relying on them, and say when you couldn't.

- **Target API**: new apps and updates must target API 36 (Android 16) since 31 August 2026. Godot 4.8 defaults to target 36, minimum 24.
  https://developer.android.com/google/play/requirements/target-sdk
- **Format**: AAB, signed with an upload key, with Play App Signing.
- **16 KB pages**: Google blocks updates without support from 1 February 2027. Native libraries must be aligned, so check any GDExtension or plugin.
  https://developer.android.com/guide/practices/page-sizes
- **Testing before production**: personal developer accounts created after 13 November 2023 need a closed test with at least 12 testers opted in for 14 days in a row. Plan for it
  early. https://support.google.com/googleplay/android-developer/answer/14151465
- **Developer verification**: Google is also extending identity verification to apps installed outside Play, by region, through 2026 and 2027. It can affect sharing APKs directly.
  https://developer.android.com/developer-verification

## Checklist
**Build**: release AAB, signed with the right key, higher version code, correct package name, no debug menus or test scenes, unneeded permissions removed. Read these
from the built file and not the preset.

**Behaviour on a real phone**: cold start, home and return, killed in the background, back button, rotation or its lock, offline, update over the previous version keeps saves, small and
tall screens, cutouts, muted, steady frame rate after ten minutes.

**Look**: launcher icon as adaptive foreground and background (432x432, key art inside the centre 264 px), a legible monochrome icon, splash screen, app name not cut off.

**Store listing**: title, short and full description, 512x512 icon, 1024x500 feature graphic, phone screenshots from the current build, privacy policy address, data safety form, content rating,
target audience, ads declaration, contact email. If children are in the audience, the Families policy applies.

**Legal**: licences and credits for every asset, font and sound, and Godot's own licence notice (`Engine.get_license_text()`) somewhere in the game.

**Recovery**: keystore and password backed up, Git tag for the build (when the user asks for one), a staged rollout, crash reports watched for the first days.

## Report
A short table of pass, fail and unverified with the evidence for each, blockers first. The user does the upload.
