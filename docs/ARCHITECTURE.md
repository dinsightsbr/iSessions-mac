# Architecture

iSessions is a single SwiftPM executable target (`Sources/iSessions`) plus a test target
(`Tests/iSessionsTests`). There is no Xcode project and no third-party dependency. The app is a
menu-bar accessory (`LSUIElement`, `.accessory` activation policy): no Dock icon, no main window.

This document is the map for contributors: the folders, the path of a refresh, the rules behind the
numbers on screen, and the reasons for the main decisions.

## Modules

| Folder | Responsibility | Key types |
| --- | --- | --- |
| `App/` | Entry point, wiring, development flags | `main.swift`, `AppDelegate` |
| `Models/` | Plain values | `Account`, `CredentialSource`, `AccountProfile`, `UsageWindow`, `UsageSnapshot`, `ConnectionState` |
| `Credentials/` | Reading the Claude Code login | `ClaudeCredentialDocument`, `KeychainCredentialReader`, `FileCredentialReader`, `SSHCredentialReader`, `CredentialLoader` |
| `Providers/` | Anthropic's endpoints | `ClaudeProvider` (HTTP), `ClaudeUsageMapper` (JSON to limits, pure) |
| `Services/` | Behaviour | `AppStore` (state and refresh), `AccountFetcher` (one refresh of one account), `PaceEstimator` and `AccountAdvisor` (pure), `HistoryBuilder` (pure), `ClaudeCommand` (the commands the app offers to copy), `NotificationService`, `DemoData` |
| `Storage/` | Files on disk | `AccountStore` (`accounts.json`), `HistoryStore` (`history.jsonl`) |
| `Support/` | Shared building blocks | `Shell` (processes), `PrivateFile`, `AppPaths`, `ISO8601`, `LocalTime` (date texts in the Mac's time zone), `ShellText` (quoting), `AppInfo`, `Log` |
| `UI/` | Menu-bar item, panel and views | `StatusItemController`, `StatusPanel`, `Theme`, one view per tab |

A *window*, in the code, is one limit with a reset time: the 5-hour session, the week, the week of
one model. It has nothing to do with windows on screen.

`AppDelegate` creates the `AppStore` and the `StatusItemController`. The store is the single source of
truth: the menu-bar item and the SwiftUI views observe it and hold no data of their own. Everything
that touches the UI is `@MainActor`.

## Flow: one refresh

```
timer / panel opened / button ─▶ AppStore ─▶ AccountFetcher ─▶ CredentialLoader ─▶ Keychain, file or SSH
                                    ▲               │
                                    │               └─▶ ClaudeProvider ─▶ api.anthropic.com
                                    │                          │
             history, notifications, views ◀── UsageSnapshot ◀── ClaudeUsageMapper
```

1. **Trigger.** A timer (every 5 minutes by default, 2 to 60), opening the panel when the last
   refresh is more than 60 seconds old, the refresh button, or saving an account. All active accounts
   are refreshed in parallel, and an account that is already being read is skipped.
2. **Login.** `CredentialLoader` tries the readers of the account's source in order and uses the first
   one that has an access token:
   - *Este Mac*: the Keychain item, then `<folder>/.credentials.json`. The item is
     `Claude Code-credentials` for `~/.claude`. For another folder, Claude Code adds
     `-` and the first 8 hex digits of the SHA-256 of the folder's full path;
   - *Arquivo*: the file at the given path;
   - *SSH*: `cat` of the remote file.

   If none works, the most useful error is kept: "not found" in the fallback never hides why the first
   reader failed.
3. **Expiry.** A token that has expired is not sent. The account goes
   to *Reconectar*.
4. **Usage.** `GET https://api.anthropic.com/api/oauth/usage`, with the token in `Authorization` and
   the `anthropic-beta: oauth-2025-04-20` header.
5. **Profile.** `GET https://api.anthropic.com/api/oauth/profile`, for the e-mail, organization and
   plan. It runs on the first refresh after launch, every 6 hours, and when the user refreshes by
   hand. If it fails, the refresh still counts, the saved profile stays, and the next refresh asks
   again.
6. **Mapping.** `ClaudeUsageMapper` accepts the two shapes the endpoint uses: the `limits[]` array,
   and the older flat keys (`five_hour`, `seven_day`, `seven_day_opus`, `seven_day_sonnet`). The array
   wins and the flat keys fill the gaps. Percentages arrive as 0 to 100 and are never rescaled. Reset
   times are rounded to the minute, because the same reset can arrive as `13:59:59.99` in one answer
   and `14:00:00.24` in the next.
7. **Result.** The store keeps the snapshot, adds it to the history and checks the notifications.

What went wrong decides the state of the account:

| Failure | State | What happens next |
| --- | --- | --- |
| Expired token, login ended by Claude Code, HTTP 401 or 403 | *Reconectar* | The app offers the command to copy. The account is still read at every refresh, so it recovers by itself after the login. |
| HTTP 429 | *Limite de consultas* | Waits for `Retry-After` (at least 30 seconds), or 5 minutes without it. Refreshing by hand skips the wait. |
| No network, host unreachable, login not found, HTTP 5xx, unreadable answer | *Erro* | Tries again at the next refresh. |

## Rules

### Colours and notifications

The menu-bar text follows the most used limit of the selected account: orange from 70% and red from
90%. The bars follow the same numbers, each for its own limit. When the endpoint marks a limit as
`warning` or `critical`, its bar changes colour even below them. The menu-bar text only does so when
that limit is also the most used.

Notifications are sent at 80% and 95%, once per limit and per reset. What was already sent is kept in
memory, so a limit that is still above a threshold can notify again after the app is reopened.

### Pace

`PaceEstimator` answers one question: at the current pace, does this limit reach 100% before its
reset?

| | 5-hour session | Weekly limits |
| --- | --- | --- |
| Pace measured over | the last hour | the last 24 hours |
| History needed for that | 15 minutes | 12 hours |
| Without that history | average of the session so far | average of the week so far |
| No forecast before | 15 minutes of session | 12 hours of week |

- The rate is the change since the oldest reading in that span, and it is never negative. Readings
  from before the last reset are ignored.
- `100 - used`, divided by the rate, gives the moment of 100%. If it comes before the reset, the
  forecast is "reaches the limit" with a time. If not, it is the percentage at the reset.
- Weekly limits follow the last day because the average of the week misleads: a week spent mostly in
  its first two days would keep "running out" long after the use stopped.

### "Usar agora"

`AccountAdvisor` picks the account with the most room. It needs at least two active accounts.

1. Accounts in *Reconectar* or *Erro*, and accounts without data, are left out.
2. For each of the others, it takes what is left in the session (100 when no session is running) and
   what is left in the tightest weekly limit, whether it covers all models or one.
3. Accounts with either of them at zero are left out.
4. The score is the smaller of the two. If the week resets within 5 hours, before a session started
   now would end, the week doesn't count.
5. The highest score wins. When scores are less than 1 point apart, the account whose week resets
   first wins, because its room is lost at the reset. After that, the emptier session wins.

When every account is at a limit, the row says which one is released first, and when.

## Data on disk

All files live in `~/Library/Application Support/br.dinsights.isessions/` (`AppPaths`).

| File | Owner | Notes |
| --- | --- | --- |
| `accounts.json` | `AccountStore` | Accounts and profiles: names, folders, paths, SSH hosts and users, e-mails, organizations, plans. Never a token. Read account by account: one that can't be read doesn't take the others with it. |
| `accounts.json.invalid` | `AccountStore` | A copy of an `accounts.json` with something unreadable, made before it is replaced. If the copy fails, nothing is saved. |
| `history.jsonl` | `HistoryStore` | One reading per line. A reading equal to the previous one is skipped for up to 30 minutes. Lines older than 30 days are removed at launch and once a day while the app runs. Removing an account removes its lines. |

`PrivateFile` creates them with permission 0600 and replaces them atomically, so there is no moment
when another user of the Mac could read them. Settings are in the app's `UserDefaults`. With `--demo`,
accounts and history stay in memory and settings go to a separate domain.

## Design decisions

- **Read-only.** Refresh tokens rotate: whoever renews one invalidates the copy the others hold. If
  iSessions renewed a token and failed to write it back, it would break the Claude Code login on that
  machine. Reading only makes that impossible, and it also keeps the app out of the business of
  handling logins. The price is the *Reconectar* state, when Claude Code hasn't run for a while.
- **`/usr/bin/security` instead of the Keychain API.** Claude Code creates its item through that same
  tool, so the tool is already on the item's access list. Reading it this way normally shows no
  Keychain prompt. With the API, macOS would ask for permission for iSessions, and because the app is
  signed ad hoc it could ask again after every build. `security` prints the login to a pipe that only
  the app reads; it never appears in the arguments of a process.
- **An ephemeral network session.** The shared `URLSession` can write requests and answers to a cache
  on disk, `Authorization` header included. `ClaudeProvider` uses an ephemeral session with no cache,
  no cookies and no credential storage, so a token never reaches the disk. It also refuses every
  redirect, so a token never follows one to another address.
- **Strict SSH.** `BatchMode=yes`, because an app in the background can't ask for a password, and
  `StrictHostKeyChecking=yes`, because accepting a new server is a decision for the user, in Terminal.
  A host or user that is empty, starts with `-`, or has spaces or characters a shell interprets is
  refused, and `--` ends the options before the host. Otherwise a "host" such as
  `-oProxyCommand=...` would run a command on the Mac.
- **Processes without a shell.** `security` and `ssh` are started with argument arrays and a time
  limit, after which they are killed. The only shell the app itself talks to is the one on the
  server, and the remote path is quoted for it.
- **No control characters in folders and paths.** Quotes don't contain them: pasted in a terminal,
  Ctrl-U erases the quotes and what follows runs as another command. `CredentialSource.check` refuses
  the account before anything is read, and the app offers no command for it.
- **Pure core, thin shell.** Mapping, pace, advice and chart data take values and return values, with
  the current time as a parameter. That is where most of the tests are.
- **Glass.** `StatusPanel` is a borderless panel that doesn't activate the app. It uses
  `NSGlassEffectView` (Liquid Glass) on macOS 26 and `NSVisualEffectView` with the `.popover` material
  before that. The window is larger than the glass, so the glass's own shadow isn't cut at the edge.

## Testing

```bash
swift test
```

The tests need no account and no network. They cover:

- the login format, the Keychain item name of each folder, and which reader wins;
- the SSH arguments, and the hosts and users that are refused;
- the two shapes of the usage answer, unknown limits and reset times;
- the pace, the advice and their texts;
- the history: gaps, long periods and peaks;
- the permission of the data files, and the network session without cache or cookies;
- the states that ask for a new login, date texts and the demo data.

For anything visual, use `--demo --open` and the other development flags (see the README). CI runs
`swift build` and `swift test` on a macOS 26 runner for every push and pull request to `main`.
