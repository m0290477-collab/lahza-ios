# Lahza · لحظة

A machined-metal camera for iOS: tactile 3D dials with their own haptics and sounds, Auto + Manual
(shutter, ISO, white balance, focus with peaking, EV), live histogram and zebra, every lens, RAW/ProRAW,
eight original film looks (3D LUTs authored in `tools/make_assets.py`) on photos and video, a session roll,
macro, three free material themes, and a Lock Screen / Control Center capture extension. English + Arabic.

No accounts, no analytics, no network calls.

- `app/` XcodeGen project (`app/project.yml`), generated on CI.
- `tools/` asset + string generators (all sounds, LUTs and textures are original and generated here).
- CI: `.github/workflows/testflight.yml` (manual, owner-only, TestFlight upload only), `screens.yml` (UI tests + simulator screenshots).

© 2026 IRQUS. All rights reserved.
