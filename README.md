**English** · [한국어 설명 보기](README.ko.md)

<div align="center">
  <img src="docs/images/codexswitch-icon.png" width="104" alt="CodexSwitch app icon">
  <h1>CodexSwitch</h1>
  <p><strong>Switch your actual ChatGPT and Codex accounts in one second.</strong></p>
  <p>Choose an account from the menu bar, and ChatGPT reopens signed in to it.</p>
  <p>
    <a href="https://github.com/heeeete/CodexSwitch/releases/latest"><img src="https://img.shields.io/badge/Download-latest-5865E8?style=flat-square&logo=apple&logoColor=white" alt="Download the latest version"></a>
    <img src="https://img.shields.io/badge/macOS-14%2B-30363D?style=flat-square&logo=macos&logoColor=white" alt="macOS 14 or later">
    <img src="https://img.shields.io/badge/Apple%20Silicon-arm64-42B7B3?style=flat-square" alt="Apple Silicon">
  </p>
</div>

## Features

- **Codex / Claude tabs** — View each service's accounts and usage separately. Selecting a tab changes the view; **Switch Account** changes the actual sign-in. The menu bar shows the selected service's icon next to the numbers.
- **Account switching** — Switch between saved accounts without opening a terminal.
- **Usage overview** — See remaining Codex usage, the time until reset, how much you used today, and whether your current pace lasts until reset at a glance.
- **Reset credits** — View the current account’s available credits in order of soonest expiry. Remaining time is shown in a compact format such as `5d 20h`, and credits are fetched automatically.
- **Auto-refresh** — Refresh usage and reset credits every minute, even when the menu is closed. It is enabled by default, and your preference is saved between launches.
- **Launch at login** — Start automatically when you log in to your Mac. Enabled by default; turn it off in Settings anytime.
- **App updates** — Automatically check for updates and show a restart prompt at the bottom of the menu when an update is ready.
- **Account management** — Add new accounts and remove accounts saved on this Mac.

## Installation

1. Download the Apple Silicon ZIP from the [latest release](https://github.com/heeeete/CodexSwitch/releases/latest).
2. Unzip it and open `CodexSwitch.app`. On first launch, it installs itself in **Applications** and reopens automatically.
3. Click the CodexSwitch icon in the menu bar. If another instance of CodexSwitch is running, quit it, then click **Try Again** in the installation prompt.

> [!NOTE]
> The release app is signed with an Apple Developer ID and notarized by Apple. Once installed, it runs in the menu bar. If `/Applications` is not writable, it uses your personal `~/Applications` folder instead.

If you are using a version earlier than `0.3.0`, download and replace the app manually once.
Starting with `0.3.0`, the app checks for updates every hour. After downloading and verifying an
update, it displays **“An update is ready. Restart now?”** Click **Restart** to update and
relaunch CodexSwitch only. If an account operation is in progress, the button becomes available
once that operation finishes.

## Requirements

- macOS 14 or later
- An Apple Silicon Mac
- For Codex: the official Codex CLI or ChatGPT desktop app
- For Claude: the official Claude desktop app

## Usage

1. If you are already signed in to the Codex CLI or ChatGPT, your existing account is imported automatically.
2. If you have no accounts, click **Add Account** and sign in through your browser. Your current account and any running ChatGPT app remain unchanged.
3. To switch accounts, hover over **Switch Account** and select an account from the submenu on the right.
4. To remove an account saved on this Mac, choose it from **Remove Account**.

Removing an account only deletes its Codex authentication data on this Mac. It does not delete your actual ChatGPT account.

After switching accounts, restart your client to use the new account:

- **Desktop app** — By default, CodexSwitch automatically quits the running ChatGPT app and reopens it with the new account. If you turn off **Open ChatGPT after switching**, reopen the app yourself.
- **Codex CLI** — Quit any running Codex CLI session and start it again after switching accounts. CLI sessions are not restarted automatically.

## Usage Data

Usage is based on recent records. After switching accounts, “No usage data” may appear until new usage is recorded.

### Claude Desktop

The **Claude** tab imports the account signed in to Claude Desktop and shows its remaining five-hour and weekly usage.
By default it reads the usage records Claude Desktop keeps on this Mac. This needs no Keychain approval or network
request, and shows the figures and time of Claude's last record. Opening or restarting Claude creates a new record.

Click **Refresh** and allow access to **Claude Safe Storage** in the macOS Keychain to also fetch live usage and reset
times. Background refresh never opens a Keychain permission prompt. Live lookup is an unofficial path that depends on the
desktop sign-in session, so Claude-side changes or policy may reject it; the desktop records are still shown when it does.

A weekly limit that applies to one model only, such as Fable, is available from live lookup only. After a successful
lookup it is shown with the model name (“Fable weekly remaining”); it is not shown when only desktop records exist.

If only one window has a value, that value is shown. When there is none, the tab explains why (no record yet, a stale
record, an organization that cannot be told apart, a denied request) and what to do next. Current values are also
available in Claude under **Settings → Usage**.

**Add Account** closes Claude and opens its sign-in screen. After sign-in or cancellation, the previous account is restored.
**Switch Account** waits for Claude to quit completely, then restores the selected account's encrypted authentication cache
and cookies. Enable **Open Claude after switching** to reopen it automatically. Refresh and reopen preferences are saved
separately for each service.

Accounts and usage can be read from the desktop sign-in even before a Code OAuth token exists.
If a saved sign-in session expires, open Claude with that account and refresh again. A server-revoked session requires a new
sign-in. This feature manages Claude Desktop; it does not change the account of separately running Claude Code CLI sessions.

## Data and Accounts

- Account information is stored on this Mac and is not sent to a separate CodexSwitch server.
- Existing sign-in information is backed up locally before switching accounts.
- Claude profiles are stored in `~/Library/Application Support/CodexSwitch/Claude`, with authentication caches and cookies kept encrypted. The original Claude Keychain entry is not changed.
- Avoid changing the same accounts in other tools while CodexSwitch is switching or removing an account.

## Open Source and Notices

CodexSwitch includes [`codex-auth`](https://github.com/Loongphy/codex-auth), which is licensed under the MIT License. See [Third-party notices](THIRD_PARTY_NOTICES.md) for full attribution and licensing details.

No separate open-source license applies to CodexSwitch’s own source code. CodexSwitch is not affiliated with or endorsed by OpenAI or Anthropic. ChatGPT, Codex, and Claude are trademarks of their respective owners.
