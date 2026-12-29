# Voxlace

Record or import audio on your iPhone, transcribe it on the device (offline), search every recording, play from any
line, edit and export TXT, SRT or audio clips. App Store: “Voxlace: Record & Transcribe”.

This is the complete source code of the iOS app (Flutter + Swift), published under the
**GNU General Public License v3.0 or later** (see `LICENSE`), as required by the speech engine it uses.

## Components

- **tinyasr** (github.com/dkaraush/tinyasr, GPL-3.0-or-later with an app-store exception, see
  `assets/licenses/tinyasr_exception.md`): speech recognition and language identification. Models trained mainly on
  YODAS v3 (ESPnet, CC BY 3.0). Model files are mirrored at github.com/pbcquoc/tinyasr-models.
- **Silero VAD** (MIT).
- Sample recordings from Google FLEURS (CC BY 4.0).
- Dart packages: see `pubspec.yaml` / `pubspec.lock` (their licences are shown by Flutter's licence registry).

## Build

Requirements: Flutter 3.50+, Xcode 26, rustup (`rustup target add aarch64-apple-ios`).

```sh
tool/fetch_engine.sh          # builds libtinyasr.a at the pinned commit and downloads the bundled models (SHA-256 checked)
flutter pub get
flutter build ios --release   # set your own signing team in ios/Runner.xcodeproj
```

Other languages are downloaded by the app on demand from the model mirror.

UI translations live in `assets/l10n/<code>.json` (English is the source); `python3 tool/l10n_check.py` validates them
and `python3 tool/gen_ios_l10n.py` regenerates the iOS `InfoPlist.strings`.

On-device tests use Patrol (`patrol_test/`, `tool/device_test.sh`, needs `DEVICE=<udid>`).

## Licence

Copyright (C) 2026 the Voxlace author.

This program is free software: you can redistribute it and/or modify it under the terms of the GNU General Public
License as published by the Free Software Foundation, either version 3 of the License, or (at your option) any later
version. It is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied
warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE. See `LICENSE` for details.

“Voxlace” and the app icon are not covered by the licence grant for use as the name or icon of other apps.
