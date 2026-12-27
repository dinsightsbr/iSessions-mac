# Changelog

All notable changes to iSessions are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this project
adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [0.1.0] (Unreleased)

First public version.

### Added

- The usage limits of your Claude accounts in the menu bar: the 5-hour session, the week, and the
  weekly limits of single models.
- Accounts from this Mac (one per Claude Code folder), from a credentials file, or from a server over
  SSH. Read-only: iSessions never signs in, renews a token or changes a credential.
- **Todas**: all accounts side by side, with the account that has the most room now.
- **Resumo**: every limit of one account, with reset time, countdown and pace forecast.
- **Histórico**: charts for 24 hours, 7 days and 30 days.
- **Contas**: add, test, edit, pause and remove accounts, plus the settings.
- Notifications when a limit reaches 80% and 95%.
- Expired logins shown as **Reconectar**, with the command to copy.
- Liquid Glass on macOS 26 and the system material on macOS 14 and 15.
- `--demo`, which shows the app with sample accounts and no network.

[0.1.0]: https://github.com/dinsightsbr/iSessions-mac/commits/main
