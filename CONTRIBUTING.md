# Contributing to iSessions

Thanks for your interest in iSessions! Bug reports, ideas, fixes and translations are all welcome.
You can write in **English or Portuguese**.

By participating you agree to follow the [Code of Conduct](CODE_OF_CONDUCT.md).

> **Never paste a token, an e-mail address or your `accounts.json`** in an issue, a pull request, a
> test or a screenshot. If a token was exposed, sign out and sign in again in Claude Code.

## Ways to help

- **Report a bug** with the [bug report form](https://github.com/dinsightsbr/iSessions-mac/issues/new?template=bug_report.yml).
  Include your macOS and iSessions versions, where the account comes from (this Mac, file or SSH) and
  the steps to reproduce.
- **Suggest a feature** with the [feature request form](https://github.com/dinsightsbr/iSessions-mac/issues/new?template=feature_request.yml).
  For anything large, please open an issue to discuss it before writing code.
- **Localize the app.** The interface is in Brazilian Portuguese only. Moving the strings to a
  String Catalog and adding English (and other languages) is one of the most useful contributions
  right now; open an issue first so we can agree on the approach.
- **Security issues** go through private reporting, not public issues: see [SECURITY.md](SECURITY.md).

## What iSessions will not do

The app is read-only on purpose. Please don't send changes that make it:

- write, copy or move a credential;
- renew a token or sign in to an account;
- send prompts to a model;
- talk to any host other than `api.anthropic.com` and the user's own SSH servers;
- collect any kind of telemetry.

## Setting up

You need a Mac with **Xcode 26 or later** (the code uses Liquid Glass from the macOS 26 SDK). There
are no dependencies to install, and you don't need a Claude account to work on the interface.

```bash
git clone https://github.com/dinsightsbr/iSessions-mac.git
cd iSessions-mac
swift build
swift test
.build/debug/iSessions --demo --open     # sample accounts, no network
```

`bash scripts/run-dev.sh` runs the debug build with your real accounts. `bash scripts/build-app.sh`
builds `build/iSessions.app`. Notifications and Open at login work only in the `.app`.

Read [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) for the module map, the path of a refresh and the
rules behind the forecast and the advice.

## Making a change

1. Fork the repository and create a branch from `main`.
2. Keep the change focused: one fix or feature per pull request.
3. Make sure `swift build` has **no warnings** and `swift test` passes.
4. Add or update tests for logic. Parsing, pace, advice, history and the SSH checks are testable
   without a window, an account or the network; keep new logic the same way. Fixtures use made-up
   values only (`example.com` addresses, fake tokens).
5. For visual changes, attach before/after screenshots. Take them with `--demo`, so they show no real
   account:

   ```bash
   .build/debug/iSessions --demo --open --tab history --frame-file /tmp/frame.txt &
   sleep 3 && screencapture -x -R"$(cat /tmp/frame.txt)" shot.png
   ```

   The panel is translucent, so put something plain behind it first.
6. Update `README.md`, `README.pt-BR.md` and `CHANGELOG.md` (under the version marked **Unreleased**)
   when the change is visible to users.
7. Open the pull request and fill in the template.

## Code style

- Swift 5 language mode, `swift-tools-version:5.9`, deployment target macOS 14. Anything newer goes
  behind `#available` with a fallback.
- UI types are `@MainActor`. No force-unwrapping of external data (JSON, processes, files).
- No `print` in app code: use the `Log` loggers (`Logger` with subsystem `br.dinsights.isessions`).
  Never log a token or the contents of a credential.
- External processes are started with argument arrays, never by building a shell string. The one
  command that runs in a remote shell, the `cat` over SSH, quotes its path.
- Files with user data are written through `PrivateFile`, so they are created with permission 0600.
- Write code and comments in English; comments explain *why*, not *what*. UI strings are in
  Portuguese for now.
- Four-space indentation (see `.editorconfig`).
- Keep the app dependency-free. A change that adds a dependency needs a strong reason and a
  discussion first.

## Commit messages

Short imperative subject line in English (for example `Fix the countdown past a reset`), with a body
explaining what and why when it isn't obvious.

## License

By contributing, you agree that your contributions are licensed under the [MIT License](LICENSE).
