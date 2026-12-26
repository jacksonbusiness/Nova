# Security Policy

## Supported versions

NOVA has not released a version yet. Security fixes will apply to the latest release once releases begin.

## Reporting a vulnerability

Please do **not** open a public issue for security problems.

Report vulnerabilities privately using GitHub's private vulnerability reporting for this repository (Security tab, then "Report a vulnerability"). If that option is unavailable, contact the maintainer directly and say that you have a security report. Do not include exploit details in public channels.

Include, where possible:

- A description of the issue and its impact
- Steps to reproduce, or a proof of concept
- The affected version, commit, or macOS version
- Any suggested mitigation

## What to expect

- Acknowledgment of your report within 5 business days
- An assessment and severity estimate after triage
- Coordination on a fix and disclosure timeline
- Credit in the release notes, if you want it

## Scope

In scope: the NOVA application and this repository's build and release configuration.

Out of scope: vulnerabilities in macOS or other Apple software, which should go to Apple through its security reporting process.

## Platform note

NOVA uses supported Apple APIs only and does not modify macOS sleep behavior. Reports that NOVA bypasses system security controls or uses private APIs are treated as security issues.
