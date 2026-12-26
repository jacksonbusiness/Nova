# Contributing to NOVA

Thank you for considering a contribution.

## Before you start

1. Read the [README](README.md), [architecture status](docs/ARCHITECTURE.md), [platform constraints](docs/PLATFORM_CONSTRAINTS.md), and [development workflow](docs/DEVELOPMENT.md).
2. For anything larger than a small fix, open an issue first so the approach can be agreed before work begins.
3. Do not start implementation for features whose architectural decisions are still marked open.

## Making a change

1. Fork the repository, or create a branch if you have write access.
2. Create a branch from `main` following the naming rules in [DEVELOPMENT.md](docs/DEVELOPMENT.md).
3. Make focused commits using Conventional Commits.
4. Add or update tests and documentation for your change.
5. Update `CHANGELOG.md` under `Unreleased` for user-visible changes.
6. Open a pull request and complete the template.

## Standards

- **Language and frameworks:** Swift and SwiftUI, supported Apple APIs only.
- **Deployment target:** macOS 14 or later.
- **Platform rules:** Follow [PLATFORM_CONSTRAINTS.md](docs/PLATFORM_CONSTRAINTS.md). Do not use private APIs, and do not write anything that claims NOVA can override closed-lid sleep behavior.
- **Style:** Follow the project's formatter and linter once configured. Keep `.editorconfig` settings.
- **Accessibility:** New UI must support VoiceOver, Dynamic Type where applicable, and keyboard navigation.
- **Localization:** Keep user-facing strings ready for localization.

## Reviews

Reviewers check correctness, tests, platform compliance, accessibility, and documentation. Respond to review comments with a new commit or an explanation. Do not force-push over review history without a reason.

## Code of conduct

Be respectful and constructive. Assume good intent, critique the work rather than the person, and keep discussions focused on the project.

## Licensing of contributions

By submitting a contribution, you agree that it will be licensed under the [MIT License](LICENSE) that covers this project.
