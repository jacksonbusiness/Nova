# Validation

Evidence for the technical spikes in [docs/TECHNICAL_VALIDATION.md](../docs/TECHNICAL_VALIDATION.md).

| Path | Purpose | Runs in CI? |
|------|---------|-------------|
| `spikes/run_local_checks.sh` | Builds the probes from source and runs 11 local checks (activity lifecycle, sandbox, power source). Changes no power settings. | No (needs real power assertions on a Mac) |
| `spikes/activity_hold.swift` | Holds a `ProcessInfo` activity in several modes (`end`, `exit`, `crash`, `hang`, `systemonly`). | Used by the script |
| `spikes/power_probe.swift` | Reads power source and battery charge (`snapshot`), or listens for changes (`watch <seconds>`). | Used by the script |
| `spikes/sandbox_probe.swift` | Sandboxed probe. Needs `ent_nonet.plist` and `info.plist`. | Used by the script |
| `spikes/activity_compile.swift` | Swift 6 compile check for the activity API. | Manual |
| `spikes/package_harness_main.swift` | Runs checks against the package library sources without XCTest. | Manual |
| `physical/power_change_during_session.sh` | Interactive test. Requires a charger. | No |

## Running the local checks

```bash
Validation/spikes/run_local_checks.sh
```

Expected: `Summary: 11 passed, 0 failed`. The script needs a Mac with Swift installed. It does not require Xcode.

## Running the package harness

Run from an empty scratch directory (outside the repo), with `REPO` set to the repository root:

```bash
REPO=/path/to/Nova
NK=$REPO/Packages/NOVAKit/Sources
swiftc -swift-version 6 -parse-as-library -emit-module -emit-library -module-name NOVACore \
    -o libNOVACore.dylib $NK/NOVACore/*.swift -emit-module-path NOVACore.swiftmodule
swiftc -swift-version 6 -parse-as-library -emit-library -module-name NOVASystem -I . -L . -lNOVACore \
    -o libNOVASystem.dylib $NK/NOVASystem/*.swift -emit-module -emit-module-path NOVASystem.swiftmodule \
    -framework IOKit
swiftc -swift-version 5 -module-name Harness -I . -L . -lNOVACore -lNOVASystem \
    -Xlinker -rpath -Xlinker "$PWD" $REPO/Validation/spikes/package_harness_main.swift -o harness
./harness
```

The harness is compiled in Swift 5 mode because Swift 6 treats its top-level globals as main-actor state. The package modules are compiled in Swift 6 mode.

The XCTest suites are separate: run `swift test` in `Packages/NOVAKit`. They pass (see `docs/ARCHITECTURE.md`, section 2.11).

## Controller probe (Milestone 3)

`controller_probe/` runs the real `SessionController` against the real clock, activity, scheduler, and observers. It is a command-line probe, not part of CI.

```bash
Validation/controller_probe/build.sh          # prints the path of the built binary
"$(Validation/controller_probe/build.sh | tail -1)" 5 keepDisplayOn
```

Options: `--stop-after S`, `--quit-after S` (simulated termination), `--battery-threshold N` (clamped to 5–50). Results and the physical procedures are in `docs/TECHNICAL_VALIDATION.md`, sections 11 and 12.
