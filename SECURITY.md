# Security Policy

## Supported versions

iSessions is young. Until there is a release, only the `main` branch receives security fixes; after
that, only the latest release does.

| Version | Supported |
| --- | --- |
| 0.1.x | ✅ |

## Reporting a vulnerability

**Please don't open a public issue for security problems.** Report them privately through GitHub:
go to the repository's **Security** tab and click **Report a vulnerability**
([direct link](https://github.com/dinsightsbr/iSessions-mac/security/advisories/new)).

**Never paste a token**, not even in a private report. That includes the contents of
`.credentials.json`, the output of `security find-generic-password -w`, and any `Authorization`
header. Replace it with something like `<token>`. If a token of yours was exposed, sign out and sign
in again in Claude Code, and don't wait for our answer to do it.

Please include the iSessions version or commit, the macOS version, what an attacker could do, and the
steps to reproduce. Reports in English or Portuguese are welcome.

We'll acknowledge the report as soon as we can, keep you posted while we investigate, and credit
you in the advisory and the changelog unless you prefer otherwise. Please give us a reasonable
time to release a fix before disclosing the issue.

## Scope

iSessions reads the login that Claude Code keeps on your machine, or on your server over SSH, and
sends the access token to `api.anthropic.com`. It is meant to be read-only. The areas where a
vulnerability would matter most are:

- **Token leaks.** A token, or any other part of a login, that ends up on disk, in a log, in a cache,
  in the arguments of a process, on the clipboard, in a notification or on screen, or that is sent to
  any host other than `api.anthropic.com`.
- **Execution through a host, user, folder or path.** The values typed for an account are used to
  start `/usr/bin/ssh` and `/usr/bin/security`, and to build the commands the app offers to copy. A
  vulnerability would be a value that `ssh` takes for an option, that reaches a shell on the Mac or on
  the server as code, or that makes a copied command do something else. It also counts if the value
  comes from a crafted `accounts.json`.
- **Unwanted writes.** Any change to a Keychain item, a credentials file or a server. iSessions should
  never write there. The same goes for a renewed token, or for data files (`accounts.json`,
  `history.jsonl`) that other users of the Mac can read.
- **SSH host checks.** Connecting to a server whose key is unknown or has changed.

Out of scope: issues that require an attacker who already controls your user account, the fact that
the app is signed ad hoc and not notarized, and vulnerabilities in Claude Code or in Anthropic's
services, which should be reported to Anthropic.
