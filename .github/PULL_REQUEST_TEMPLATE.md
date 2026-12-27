## What and why

<!-- What does this change, and why? Link the issue it addresses, e.g. "Fixes #12". -->

## How it was tested

<!-- Tests added or updated, and what you checked by hand (macOS version, account source, light/dark). -->

## Screenshots

<!-- For visual changes, before/after. Take them with `--demo` (see CONTRIBUTING.md), so they show
     no real account. -->

## Checklist

- [ ] `swift build` has no warnings and `swift test` passes
- [ ] Logic changes come with tests
- [ ] User-visible changes are in `CHANGELOG.md` (Unreleased) and in both READMEs when relevant
- [ ] No token, e-mail address or `accounts.json` content in the code, fixtures, screenshots or this text
- [ ] The app stays read-only: no credential written, no token renewed, no sign-in, no inference
- [ ] No new dependency, network host or telemetry
