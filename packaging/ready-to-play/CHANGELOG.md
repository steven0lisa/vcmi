# Changelog

All notable changes to the Heroes III ready-to-play Android builds.
Two editions are published per release: **CN** (`is.xyz.vcmi.rtpcn`) and
**EN** (`is.xyz.vcmi.rtp`). Both can be installed side by side.

## macOS v1.8.0.17 — 2026-12-02

### Added
- Baidu MTJ analytics on macOS via a reverse-engineered HTTP reporter
  (the official MTJ SDK ships for Android only): one anonymous launch
  session is reported per game start, with the `macOS` channel marker so
  mac installs are visible in the MTJ console.
- No key is embedded in open-source builds: the app key is injected at
  packaging time and the reporter stays silent without it.

## macOS v1.8.0.16 — 2026-12-01

### Added
- macOS ready-to-play packages, universal (arm64 + x86_64), with Heroes III
  data, 158 maps, music and the community mods bundled — no setup step and no
  update check on first launch.
- Two editions that can coexist in `/Applications`: **英雄无敌3** (Chinese UI)
  and **Heroes III** (English UI).
- Chinese edition ships the `chinese-translation` mod and a CJK font, so text
  no longer renders as tofu boxes.
- App icon matches the Android package (Heroes III angel artwork).

## v1.8.0.15 — 2026-12-01

### Fixed
- Long press (right click) was unreliable on phones:
  - long-press interval is now 500 ms on Android (desktop keeps 1000 ms)
  - tremor during a hold no longer turns the gesture into map panning
    (drift threshold 15 px → 25 px)
  - a tap followed by a hold no longer suppresses the long press for the
    whole hold duration
  - targets without an info popup no longer fall through to a left click on
    release (a long press could move the hero or press a button)
  - cancelled touches (notification shade, system gestures, app switch) now
    reset the gesture state instead of leaving it stuck

## v1.8.0.13 / v1.8.0.14 — 2026-12-01

### Fixed
- First pass at long-press reliability: Android default interval 500 ms and
  larger panning threshold.

## v1.8.0.10 — 2026-12-01

### Added
- Chinese UI: bundled the `chinese-translation` mod (full H3 text plus
  localized main-menu sprites) and disabled the Wake of Gods English
  main-menu theme when the Chinese translation is active.
- Bundled a CJK font (Source Han Sans CN) because VCMI's own fonts contain no
  Chinese glyphs — Chinese text previously rendered as diamond boxes.

## v1.8.0.9 — 2026-12-01

### Added
- Chinese edition uses a separate package id so it can coexist with the
  English build and with the official VCMI app.

## v1.8.0.6 — 2026-12-01

### Added
- Separate English (`Heroes III`) and Chinese (`英雄无敌3`) app labels via
  Android string resources.

## v1.8.0.5 — 2026-11-30

### Added
- Baidu Mobile Analytics integration (event and startup statistics).

### Fixed
- App icon: upscaled source, transparent background, outer border removed.

## v1.8.0.4 — 2026-11-30

### Added
- Launcher icon derived from the desktop Heroes III artwork.

## v1.8.0.3 — 2026-11-30

### Fixed
- App name set to `英雄无敌3`.

## v1.8.0.2 — 2026-11-30

### Fixed
- Long press on Android no longer jumps from the main menu into the map list
  (the game now opens on its main menu, the setup wizard stays skipped).

## v1.8.0.1 — 2026-11-30

### Added
- Initial ready-to-play Android build:
  - bundled Heroes III data, 158 maps, music and community mods
  - no setup wizard, no update check
  - arm64-v8a, signed with the VCMI daily keystore
