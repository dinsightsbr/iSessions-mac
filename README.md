# iSessions

[![CI](https://github.com/dinsightsbr/iSessions-mac/actions/workflows/ci.yml/badge.svg)](https://github.com/dinsightsbr/iSessions-mac/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)
![Platform: macOS 14+](https://img.shields.io/badge/platform-macOS%2014%2B-lightgrey.svg)

**English** · [Português (Brasil)](README.pt-BR.md)

The usage limits of your Claude accounts, in the menu bar of your Mac.

<p align="center">
  <img src="docs/images/overview.png" width="400" alt="The iSessions panel on the Todas tab: the account to use now at the top, then one row per account with a bar for each limit and its reset time">
</p>

iSessions is a native menu-bar app (Swift, SwiftUI and AppKit) with no dependencies. It reads the
login that Claude Code already keeps on your machine, asks Anthropic how much of each limit is used,
and shows the answer. It only reads: it never signs in, never renews a token, never changes a
credential and never sends a prompt to a model.

> **Independent project.** iSessions is not affiliated with, supported by or approved by Anthropic,
> and it relies on endpoints that are not documented. Please read
> [Not affiliated with Anthropic](#not-affiliated-with-anthropic) before you use it.

> **Language:** the app's interface is in Brazilian Portuguese for now. Localization is very
> welcome. See [Contributing](#contributing).

## Before you start

- **macOS 14 (Sonoma) or later.** iSessions does not run on Linux, on Windows or on a server. From a
  Mac, it can follow an account signed in on a server, over SSH, as long as the login there is kept
  in a file.
- **A Claude subscription** (Pro, Max or Team). The limits shown are subscription limits; an API key
  doesn't have them. A token made with `claude setup-token` doesn't work here either.
- **Claude Code**, signed in to the account you want to follow.
- **Xcode 26 or later**, to build the app. It needs macOS 15.6 or later itself, so a Mac still on
  macOS 14 can run iSessions but not build it. There is no ready-made download yet.

## Install

For now, installing means building the app and copying it to `/Applications`.

1. Install Xcode 26 or later and open it once, so it finishes setting itself up. The code uses
   Liquid Glass, which only exists in the macOS 26 SDK. The app itself still runs on macOS 14 and 15.
2. In Terminal, get the code and build it:

   ```bash
   git clone https://github.com/dinsightsbr/iSessions-mac.git
   cd iSessions-mac
   bash scripts/build-app.sh
   ```

3. Copy the app and open it:

   ```bash
   rm -rf /Applications/iSessions.app
   cp -R build/iSessions.app /Applications/
   open /Applications/iSessions.app
   ```

The icon appears in the menu bar. There is no Dock icon.

To update, quit iSessions, run `git pull` in the same folder and repeat steps 2 (only the last
command) and 3. The app is signed ad hoc, so macOS may treat a new build as a different app. If
notifications or **Open at login** stop working after an update, turn them on again.

## Your first account, in three steps

This is the usual case: one account, on this Mac.

1. **Sign in with Claude Code**, if you haven't yet. In Terminal: `claude auth login`.
2. **Add the account.** Click the iSessions icon, open the **Contas** (Accounts) tab and click
   **Adicionar conta** (Add account). Give it a name, keep **Este Mac** (This Mac) selected and leave the folder empty.
3. **Check and save.** Click **Testar conexão** (Test connection). When it shows your plan and your
   usage, click **Adicionar** (Add).

The limits now appear in the panel and in the menu bar, and refresh every 5 minutes.

## More accounts

| Source | What iSessions reads | Good to know |
| --- | --- | --- |
| **Este Mac** (This Mac) | The Keychain item Claude Code created for the folder. If there is none, `<folder>/.credentials.json`. | An empty folder means `~/.claude`. |
| **Arquivo** (File) | A credentials file saved by Claude Code, at the path you give. | A copy stops working when its token expires, because Claude Code renews the original and not the copy. |
| **SSH** | The credentials file on your server, `~/.claude/.credentials.json` by default. | See [An account on a server](#an-account-on-a-server). |

### A second account on the same Mac

Claude Code keeps one login per configuration folder. Sign in to the second account in a folder of
its own:

```bash
CLAUDE_CONFIG_DIR=~/.claude-2 claude auth login
```

Then add an account in iSessions with **Este Mac** and that same folder, `~/.claude-2`. The app shows
this command, ready to copy. From then on, `CLAUDE_CONFIG_DIR=~/.claude-2 claude` opens Claude Code
in the second account.

### An account on a server

iSessions runs the Mac's own `ssh` and reads the file with `cat`. It writes nothing on the server.
For it to work:

- your SSH key has to be loaded in the agent (`ssh-add`), because the app never asks for a password
  or a passphrase;
- you have to have connected to that host once from Terminal. iSessions refuses a server whose key it
  doesn't know, or whose key has changed;
- the login on the server has to be in a file, as it is on Linux. A login kept in another Mac's
  Keychain can't be read this way.

Aliases from `~/.ssh/config` work in the host field. If Claude Code uses another folder on the
server, change the remote path.

### When an account says "Reconectar"

A Claude Code token lasts about 8 hours, and it is Claude Code that renews it, when it runs.
iSessions never does. If you haven't used an account for a while, its token expires and the account
shows **Reconectar** (Reconnect), with a command to copy:

1. Open Claude Code in that account (`claude`, or `CLAUDE_CONFIG_DIR=<folder> claude`). This is
   usually enough.
2. If it isn't, sign in again: `claude auth login`, with the same `CLAUDE_CONFIG_DIR` in front when
   the account has its own folder.

For an account on a server, do this on the server. iSessions picks up the new login on its next
refresh.

## What it shows

Click the icon to open the panel. It opens on **Todas**. Right-click for a quick menu.

- **Menu bar.** The time left in the 5-hour session, how much of it is used, and the week:
  `2h13 42% · 7d 12%`. The text turns orange when any limit of that account reaches 70% and red at
  90%. You can show only the session, or only the icon.
- **Todas (All).** One row per account, with a bar for the 5-hour session and one for each weekly
  limit: all models, and single models when your plan has them. The right column is the reset time.
  Click an account to put it in the menu bar and open its details.
- **Usar agora (Use now).** With two or more accounts, the top of **Todas** names the one with the
  most room, counting both the session and the week. Accounts that are at a limit, or that can't be
  read, are left out. One button copies the command that opens Claude Code in that account, when its
  login is on this Mac.
- **Pace forecast.** The light part of each bar shows where the limit will be at the reset, at the
  current pace. If it would reach 100% before that, the reset time turns orange; hold the pointer over
  the line to see when. The session follows the last hour and the weekly limits follow the last 24
  hours, or the average so far when there isn't enough history. It is an estimate, not a promise.
- **Resumo (Summary).** Every limit of one account, with the percentage, the reset time, a countdown
  and the forecast in words. Extra usage appears when the account has it turned on.
- **Histórico (History).** One small chart per account, all on the same scale, for 24 hours, 7 days
  or 30 days. Pick one account to see each of its limits. iSessions only records while it is open, so
  gaps are normal.
- **Notifications.** One when a limit passes 80% and another at 95%.

Times are in your Mac's time zone.

<p align="center">
  <img src="docs/images/summary.png" width="360" alt="The Resumo tab: each limit of one account, with the percentage used, the reset time and the pace forecast">
  &nbsp;&nbsp;
  <img src="docs/images/history.png" width="360" alt="The Histórico tab: one small usage chart per account, all on the same time axis">
</p>

## Settings

They are at the bottom of the **Contas** tab, and save immediately.

| Setting | What it does |
| --- | --- |
| **Atualizar a cada** (Refresh every) | 2 to 60 minutes; 5 by default. |
| **Barra de menus** (Menu bar) | Session and week, session only, or icon only. |
| **Mostrar nome da conta na barra** (Show the account name) | Puts the account's name before the numbers. |
| **Aparência** (Appearance) | Dark, or the same as the system. |
| **Notificar em 80% e 95%** (Notify at 80% and 95%) | On by default. Works only in the `.app`. |
| **Abrir ao iniciar sessão** (Open at login) | Appears only in the `.app`. |

In the same tab you can pause, edit and remove accounts. Removing an account deletes its history from
iSessions and doesn't touch the Claude Code login.

## Privacy

- **What it reads:** the Claude Code login of each account you add, at every refresh, and nothing
  else from Claude Code. Your conversations and projects are never read.
- **Where it sends it:** the access token goes only to `api.anthropic.com`, to ask for your usage and
  your profile (e-mail, organization and plan). If you add an SSH account, the app also connects to
  your server.
- **What it saves**, in `~/Library/Application Support/br.dinsights.isessions/`, in files only your
  user can read:
  - `accounts.json`: names, sources (folder, file, or SSH host and user), e-mail, organization and
    plan. No tokens;
  - `accounts.json.invalid`: a copy of that file, made only if part of it can't be read, before the
    app saves over it;
  - `history.jsonl`: the usage readings of the last 30 days.
- **What it never does:** save a token (they stay in memory), renew a token, sign in, change a
  credential, or send a prompt to a model.
- **No telemetry**, no analytics and no update checks.

## Not affiliated with Anthropic

iSessions is an independent project. It is not affiliated with, supported by or approved by
Anthropic. "Claude" and "Claude Code" are Anthropic's trademarks, mentioned here only to say what the
app works with.

Before you use it, you should know that:

- The two endpoints it calls, `/api/oauth/usage` and `/api/oauth/profile`, are not documented. They
  can change or stop working at any time, and iSessions would stop with them.
- Anthropic's rules say that OAuth exists for the ordinary use of Claude Code and of Anthropic's own
  apps, and that third-party developers may not collect, store or intermediate Claude.ai credentials.
- We know of no explicit permission for meters like this one. iSessions reads the login on your
  machine, doesn't save it and sends it only to Anthropic. That describes how it works. It is not a
  permission.

You use it at your own risk. Read Anthropic's
[legal and compliance page](https://code.claude.com/docs/en/legal-and-compliance) and decide for
yourself. Use only accounts that are yours.

## Uninstall

1. If you turned on **Abrir ao iniciar sessão**, turn it off.
2. Right-click the icon and choose **Sair do iSessions** (Quit).
3. Delete the app, its data and its settings:

   ```bash
   rm -rf /Applications/iSessions.app
   rm -rf ~/Library/Application\ Support/br.dinsights.isessions
   defaults delete br.dinsights.isessions
   defaults delete br.dinsights.isessions.demo
   ```

   The last line is for the settings of the [demo](#development). If you never ran it, the command
   answers that the domain was not found, and that is fine.

Your Claude Code logins stay as they are.

## Development

```bash
swift build                     # debug build
swift test                      # unit tests
bash scripts/run-dev.sh         # runs the debug build with your real accounts
bash scripts/build-app.sh       # release build, signed ad hoc, in build/iSessions.app
```

You don't need an account to try the interface. The demo has five made-up accounts, makes no network
request, and doesn't read or change your accounts and history:

```bash
.build/debug/iSessions --demo --open
```

The other flags work together with `--open`. Accounts are counted from 0.

| Flag | Effect |
| --- | --- |
| `--demo` | sample accounts and history, kept in memory |
| `--open` | opens the panel at launch |
| `--tab all\|summary\|history\|accounts` | opens the panel on that tab |
| `--then-tab <tab>` | switches to another tab shortly after, to check the resize |
| `--history-metric session\|weekly` | what the history compares |
| `--history-range 24h\|7d\|30d` | the period of the history |
| `--history-account <n>` | shows the history of one account |
| `--edit <n>` | opens the edit form of one account |
| `--expired-login <n>` | shows one account with its token expired; only with `--demo`, and works without `--open` too |
| `--frame-file <file>` | writes the panel's rectangle as `x,y,w,h`, ready for `screencapture -R` |

Notifications and **Open at login** work only in the `.app`. Logs use the subsystem
`br.dinsights.isessions`:

```bash
log stream --predicate 'subsystem == "br.dinsights.isessions"'
```

## Architecture

```
Sources/iSessions/
  App/          entry point, AppDelegate, development flags
  Models/       accounts, limits, connection state
  Credentials/  the Claude Code login format and its readers (Keychain, file, SSH)
  Providers/    the two HTTP requests, and the JSON turned into limits
  Services/     refresh, app state, pace, "Usar agora", history, notifications, demo data
  Storage/      accounts.json and history.jsonl
  Support/      processes, dates, private files, logging
  UI/           menu-bar item, glass panel, one view per tab
```

See [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) for the path of a refresh, the exact rules and the
reasons behind them.

## Contributing

Contributions are welcome, in English or Portuguese: bug reports, ideas, fixes, and especially
localization of the interface. Please read [CONTRIBUTING.md](CONTRIBUTING.md) and the
[Code of Conduct](CODE_OF_CONDUCT.md). To report a security issue, see [SECURITY.md](SECURITY.md).
Never paste a token in an issue.

## License

[MIT](LICENSE) © 2026 Data Insights
