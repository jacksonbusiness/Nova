# Development Workflow

## Branches

- `main` is the default branch and must always be in a releasable state once the project builds.
- Create feature work on a short-lived branch from `main`:
  - `feature/<short-description>`
  - `fix/<short-description>`
  - `docs/<short-description>`
  - `chore/<short-description>`
- Do not commit directly to `main` after the first commit. Use pull requests.

## Commits

Use [Conventional Commits](https://www.conventionalcommits.org/):

```
<type>(<optional scope>): <short summary in the imperative mood>
```

Types: `feat`, `fix`, `docs`, `refactor`, `test`, `chore`, `ci`, `build`, `perf`.

Keep commits focused. One logical change per commit.

## Pull requests

- Keep pull requests small enough to review in one sitting.
- Fill in the pull request template completely.
- Every pull request needs at least one approving review before merge, once a second maintainer exists. Until then, the author self-reviews against the checklist and records the result in the description.
- Merge with squash unless there is a reason to keep history.

## Quality gates

Once the Xcode project exists, every pull request must:

1. Build for macOS 14+ with no warnings introduced by the change.
2. Pass all unit tests.
3. Pass any linter or formatter configured by the project.
4. Satisfy [PLATFORM_CONSTRAINTS.md](PLATFORM_CONSTRAINTS.md) for platform-facing changes.
5. Update documentation and `CHANGELOG.md` under `Unreleased` when behavior changes.

The exact commands and CI configuration are open decisions. See [ARCHITECTURE.md](ARCHITECTURE.md).

## Versioning and releases

- Use [Semantic Versioning](https://semver.org/).
- Record user-visible changes in `CHANGELOG.md` under `Unreleased`, then move them under the new version when releasing.
- Tag releases as `vMAJOR.MINOR.PATCH`.

## Local setup

Requirements:

- macOS 14 or later (the deployment target)
- Xcode 27.3 or later, installed in `/Applications/Xcode.app`. Command Line Tools alone are not enough, because XCTest and `xcodebuild` need Xcode.
- After installing Xcode, run `sudo xcode-select -s /Applications/Xcode.app` and `xcodebuild -runFirstLaunch` once.

Clone and build:

```bash
git clone https://github.com/jacksonbusiness/Nova.git
cd Nova

# Application: build, then run the test suite
xcodebuild -project NOVA.xcodeproj -scheme NOVA -destination 'platform=macOS' test

# Package: core and system logic
cd Packages/NOVAKit && swift test && cd -
```

Run the app from Xcode by opening `NOVA.xcodeproj` and pressing Run (⌘R). To run from the command line:

```bash
xcodebuild -project NOVA.xcodeproj -scheme NOVA -destination 'platform=macOS' -derivedDataPath build build
open build/Build/Products/Debug/NOVA.app
```

Signing: the project uses ad-hoc signing (`CODE_SIGN_IDENTITY = -`), which runs locally without an Apple developer account. Distribution signing requires a team ID; that change is made when a distribution channel is chosen (see [ARCHITECTURE.md](ARCHITECTURE.md), section 4).

Local validation of platform behavior: see [TECHNICAL_VALIDATION.md](TECHNICAL_VALIDATION.md) and `Validation/spikes/run_local_checks.sh`.

## Project layout

| Path | Contents |
|------|----------|
| `NOVA.xcodeproj` | Application project and shared `NOVA` scheme |
| `App/` | Application target: entry point, composition root, root view, entitlements |
| `AppTests/` | Application tests (hosted by the app) |
| `Packages/NOVAKit/` | Swift package: `NOVACore` (pure logic) and `NOVASystem` (OS adapters), with tests |
| `Validation/` | Technical spikes and the scripts that reproduce them |
| `docs/` | Architecture, platform constraints, validation results, and this workflow |
| `.github/workflows/ci.yml` | Package and application build and test |

Keep presentation (`App/`) separate from system logic (`Packages/NOVAKit`). Views must not call power or activity APIs directly; they go through dependencies provided by `AppEnvironment`.

## Build location rule (required)

Build and test only into Xcode's default DerivedData location (omit `-derivedDataPath`), or into the project's `build/` directory only in CI. Each build of `NOVA.app` into another folder registers another copy with LaunchServices under the same bundle identifier. Then the copy that runs, including the copy XCUITest launches, can be an old build. This caused a blank placeholder window and five failing UI tests (TECHNICAL_VALIDATION.md, section 17).

To inspect the registered copies: `lsregister -dump | grep 'NOVA.app'`. To remove a stale copy, unregister it with `lsregister -u <path>` and delete its folder.

