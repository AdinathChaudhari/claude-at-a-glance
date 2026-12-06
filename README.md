<!--
GitHub metadata, applied in repo Settings (not rendered):
About: Track Claude session, weekly & per-model usage limits with reset times from the macOS menu bar — a native Swift/SwiftUI MenuBarExtra app on Claude Code's own login & usage endpoint.
Topics (ranked): claude, claude-code, anthropic, usage-tracker, rate-limits, menu-bar, menubar-app, macos, macos-app, swift, swiftui, menubarextra, developer-tools, productivity, ai-tools
Social preview: docs/media/hero-glass.jpg from docs/media/hero.png
-->

# Claude at a Glance — Usage Menu Bar App for macOS

**Your Claude Code limits, one click away.**  
*A tiny menu bar app that mirrors Claude Code's `/usage` screen: session and weekly bars with reset times, and your session percent in the menu bar.*

![License: MIT](https://img.shields.io/badge/license-MIT-blue)
![Swift 6](https://img.shields.io/badge/swift-6-orange)
![macOS 14+](https://img.shields.io/badge/macOS-14%2B-lightgrey)

<img src="docs/media/hero-rounded.png" width="720" alt="claude-at-a-glance: a small character pulls down a panel of three usage bars from the menu bar">

| I want to… | Where | What it is |
|---|---|---|
| **See my limits without typing `/usage`** | [`Sources/ClaudeAtAGlance`](Sources/ClaudeAtAGlance) | The menu bar app: popover with one bar per limit |
| **Build the app** | [`scripts/build-app.sh`](scripts/build-app.sh) | Produces `build/Claude at a Glance.app` |
| **Reuse the logic** | [`Sources/GlanceCore`](Sources/GlanceCore) | Parsers (usage and stats), formatters, credential reader, usage client, stores |
| **Check it works** | [`Tests/GlanceCoreTests`](Tests/GlanceCoreTests) | XCTest suite with a sanitized fixture |

## Download

1. Get the latest `Claude-at-a-Glance-<version>.zip` from [Releases](https://github.com/AdinathChaudhari/claude-at-a-glance/releases/latest) and unzip it.
2. **Drag the app to Applications.**
3. **Open it once.** The app is not notarized, so macOS asks first: on macOS 15 or later, go to System Settings, Privacy & Security, and click **Open Anyway**. This is a one-time step.
4. **Updates are announced in the menu.** About once a day the app checks GitHub, and shows "Update available" in its popover when a newer version exists. That one request to GitHub is the only other network call it makes.

No release yet, or you would rather build it yourself? Use the quick start below.

## Quick start

```bash
git clone https://github.com/AdinathChaudhari/claude-at-a-glance.git
cd claude-at-a-glance
scripts/build-app.sh
open "build/Claude at a Glance.app"
```

1. **Sign in to Claude Code** once, in a terminal, if you have not already.
2. **Build and open** the app with the commands above. A percentage appears in the menu bar.
3. **Click the percentage** to see every limit with its reset time.
4. **Add it to Login Items** by hand: System Settings, General, Login Items, then add the app.

That's it. Everything below is detail.

---

## Demo

The logic is covered by tests that run against a sanitized sample response with made-up numbers. A real run of the suite:

```text
$ swift test
	 Executed 4 tests, with 0 failures (0 unexpected)     # appearance setting
	 Executed 8 tests, with 0 failures (0 unexpected)     # last credit figures kept, per account
	 Executed 9 tests, with 0 failures (0 unexpected)     # usage credits
	 Executed 9 tests, with 0 failures (0 unexpected)     # reset and number formatter
	 Executed 1 test, with 0 failures (0 unexpected)      # fixture loads
	 Executed 10 tests, with 1 test skipped and 0 failures (0 unexpected)    # parser (1 opt-in live test skipped)
	 Executed 11 tests, with 0 failures (0 unexpected)    # local stats: tokens, streak, models
	 Executed 9 tests, with 0 failures (0 unexpected)     # store: polling, debounce, backoff
	 Executed 3 tests, with 0 failures (0 unexpected)     # update checker
	 Executed 2 tests, with 0 failures (0 unexpected)     # update state
	 Executed 66 tests, with 1 test skipped and 0 failures (0 unexpected)
```

---

## What it shows

<!-- <img src="docs/media/popover-light.png" width="320"> <img src="docs/media/popover-dark.png" width="320"> -->

- **Menu bar:** your current session percent, for example `13%`. It shows `–` until the first data arrives, and adds `⚠` only when the numbers are stale (older than 15 minutes) or the login needs attention. A brief network hiccup with fresh data does not trigger it. The text is tinted orange or red when any limit is near its cap.
- **Popover (about 320 pt wide):** one row per limit, in the same order as `/usage`.
  - **Current session**
  - **Current week (all models)**
  - **Current week (a specific model)**, one row per model-scoped weekly limit
  - **Usage credits**, when your account reports them: "$X of $Y used" with what is left this month and any prepaid balance, or "Out of credits" / "Off". Once credits are off, the row keeps the last "$X of $Y used" and bar it saw, greyed, with the date ("Out of credits · as of Nov 30"). Those figures are saved locally in the app's settings. This row never tints the menu bar.
- **Each row:** a bold label, a horizontal bar, "N% used" on the right, and "Resets 2:40pm" (same day) or "Resets Nov 29 at 5:30am" underneath, in your local time zone.
- **Colours:** blue normally, orange from 75%, red from 90%, or whatever severity the server reports.
- **Footer:** "Updated <time>", a Refresh button (⌘R), a ◐ appearance button (System / Light / Dark) and a Quit button (⌘Q). During a short outage with fresh data it reads "as of <time> · retrying".

### Stats tab

A segmented control at the top switches between **Limits** (the default) and **Stats**; the app remembers your last choice. Stats reads Claude Code's local `~/.claude/stats-cache.json` and shows:

- **Today:** total tokens, a thin bar per model, and message and tool-call counts.
- **Last 7 days:** one small bar per day with weekday initials, today highlighted, and the week's total.
- **All time:** sessions, messages, current streak, busiest hour, and the date of your first session.

The file is re-read when you open the Stats tab and every 5 minutes. If it does not exist you see "No stats yet. Run Claude Code once."; if it cannot be read you see "Stats format changed."

The popover looks like this, with illustrative numbers:

```
Current session                        42% used
[#################-----------------------]
Resets 2:40pm

Current week (all models)              18% used
[#######---------------------------------]
Resets Nov 29 at 5:30am

Updated 10:41am                [Refresh] [Quit]
```

## How it gets data

1. **Reads Claude Code's existing login** from the macOS Keychain, by running `/usr/bin/security find-generic-password` for the `Claude Code-credentials` item.
2. **Calls the same usage endpoint** that `/usage` uses, with that token, over HTTPS to `api.anthropic.com`.
3. **Draws the answer.** It never refreshes the token, never writes to the Keychain, and never stores the token anywhere. It reads the token again on each poll and never logs it.

Polling: every 5 minutes. Opening the popover does not fetch; press Refresh for the latest numbers (it waits 10 seconds between presses). If the server answers with rate-limit or server errors, the app backs off for 5, then 10, then 20 minutes, and returns to 5 minutes after the first success.

> **Caveat: the endpoint is unofficial.** It is the one Claude Code itself calls, but it is not a documented public API. Anthropic can change or remove it at any time, and this app would then stop working until it is updated. The parser is deliberately lenient, and when the format changes in a way it cannot read, the app says so instead of showing wrong numbers.

### Privacy

- Nothing leaves your Mac except the request to Anthropic's usage endpoint, made with your own Claude Code token, and a once-a-day check of this repo's latest GitHub release (no token, no personal data).
- There is no analytics, no telemetry, no server of mine, and no third party.
- The Stats tab only reads Claude Code's local stats file on your Mac. It is never sent anywhere.
- The credits row saves your last "$X of $Y used" in the app's local settings, tagged with a one-way hash of your account and organization ids from `~/.claude.json`, so figures are never shown to a different account. If the account cannot be read, nothing is saved or shown. The ids themselves are not stored, and nothing is sent anywhere.
- The token is held in memory for the duration of a request. It is not written to disk, logged, or sent anywhere else.
- The app is open source so you can check all of this: the Keychain read lives in [`CredentialReader.swift`](Sources/GlanceCore/CredentialReader.swift) and the request in [`UsageClient.swift`](Sources/GlanceCore/UsageClient.swift).

## States and troubleshooting

| You see | What it means | What to do |
|---|---|---|
| `–` in the menu bar | No data yet | Wait a few seconds, or click Refresh |
| "Claude Code not signed in." | No Claude Code login found in the Keychain | Run `claude` in a terminal and sign in |
| "Login expired. Open Claude Code to refresh." | The token has expired, or the server rejected it | Open Claude Code once; it refreshes its own login, and the app picks it up on the next poll |
| "Offline, retrying." | The request could not reach Anthropic, and the last numbers are over 15 minutes old | Check your connection; it retries on its own. Newer data just shows "retrying" in the footer |
| "Usage format changed. Update the app." | The endpoint now returns something the parser cannot read | Pull the latest version and rebuild, or open an issue |
| Dimmed values with "as of <time>" | A login or format problem, or the last good numbers are over 15 minutes old. Short network errors with fresh data do not dim anything | Fix the cause shown above |
| A Keychain prompt appears | macOS is asking whether the app may read the Claude Code item | Allow it; "Always Allow" avoids asking again |

## Requirements

- macOS 14 or later
- To build from source: Xcode command line tools with Swift 6 (`xcode-select --install`). Not needed for the downloaded app.
- Claude Code installed and signed in (a Claude subscription login, not an API key)

## Roadmap

- **Launch at login** as a built-in toggle, so the manual Login Items step goes away
- Hover details, if a future macOS lets menu bar extras support it

## License

MIT. See [LICENSE](LICENSE).

This is an independent project. It is not made by, affiliated with, or endorsed by Anthropic. "Claude" is a trademark of Anthropic.
