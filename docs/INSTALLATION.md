# Installation

**Status:** NOVA is not distributed yet. This describes building it from source. Distribution preparation is in DISTRIBUTION.md.

## Requirements

- macOS 14 or later.
- Full Xcode 27.3 or later (Command Line Tools alone are not enough).

## Build and run from source

```bash
git clone https://github.com/jacksonbusiness/Nova.git
cd Nova
xcodebuild -project NOVA.xcodeproj -scheme NOVA -destination 'platform=macOS' build
open ~/Library/Developer/Xcode/DerivedData/NOVA-*/Build/Products/Debug/NOVA.app
```

Build only into Xcode's default location (see DEVELOPMENT.md, "Build location rule"). A second copy of the app elsewhere can confuse which build runs.

## Launch at login

Turn on "Open NOVA at login" in Settings. macOS may ask you to approve it in System Settings › General › Login Items.
