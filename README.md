# AI Usage Monitor

A macOS menu bar app that shows how much of your Codex, Claude, Gemini (Antigravity) and Cursor limits is left, including the Claude and GPT models in Antigravity. Click the gauge icon to see each plan and its monthly price and, for each limit:

- a health bar with the percentage left
- when it resets, and how long until then
- how many banked resets you have left and when each one expires, where the CLI reports them

![The panel, with made-up numbers](docs/panel.png)

## Install

Requires macOS 14 or later, on Apple silicon or Intel.

```bash
curl -fsSL https://raw.githubusercontent.com/NyuTartaros/ai-usage-monitor/main/install.sh | bash
```

Run the same command again to update. To remove the app:

```bash
curl -fsSL https://raw.githubusercontent.com/NyuTartaros/ai-usage-monitor/main/install.sh | bash -s -- --uninstall
```

The app is not notarized by Apple. The command above opens it without a warning. If you download the zip in a browser instead, macOS blocks the first launch, and you have to allow it in System Settings > Privacy & Security.

## Sign in to the CLIs

The app asks the official command line tools, so each one must be installed and signed in on that Mac. A tool that is missing only affects its own section.

| Section | Needs | What the app runs |
| --- | --- | --- |
| Codex | ChatGPT desktop app or [Codex CLI](https://developers.openai.com/codex/cli) | `codex app-server`, method `account/rateLimits/read` |
| Claude | [Claude Code](https://code.claude.com/docs/en/setup), signed in with a subscription | `claude -p`, control request `get_usage`, and `claude auth status --json` for the plan, with `~/.claude.json` |
| Gemini | [Antigravity CLI](https://antigravity.google/docs/cli/reference/) with `agy usage` | `agy usage --json`, and `agy acp` for the plan name |
| Cursor | [Cursor CLI](https://cursor.com/cli), after `cursor-agent login` | the `/usage` screen of `cursor-agent` |

Cursor only appears when its CLI is installed.

These are account queries, like typing `/usage` or `/status`. No prompt is sent to a model, so checking does not use up your limits. The app checks every 5 minutes (Cursor every 30), and when you open the panel.

Good to know:

- The CLIs report the plan but not its price. Prices are US list prices for monthly billing, read from each vendor's website on 2026-12-21. Taxes, discounts, yearly billing and other countries can differ. They are in [Plans.swift](Sources/UsageCore/Plans.swift).
- Claude Code keeps reporting the plan from your last sign-in after you change it. The app uses the profile that Claude Code refreshes by itself, so a change shows up once that has happened. To force it, run `claude auth login`.
- Google AI Ultra comes in two sizes with the same name. The app tells them apart by the tier id Antigravity reports. Plans without a known price show only their name.
- To get the plan name, the app opens an empty Antigravity session every 6 hours in a temporary folder, sends nothing, and deletes the folder.
- The Cursor CLI shows usage only on its interactive screen, so the app opens that screen in a hidden terminal and reads it. A Cursor update could break this. Cursor gives the reset day but no time. If your `cursor-agent` command has switched to the Grok CLI, there is no Cursor section.
- Opening the Cursor CLI yourself can update it or switch it to the Grok CLI. The app turns both off for its own checks.
- Percentages are rounded the same way as in each CLI.
- "No resets left" means zero. When a CLI does not report resets, the panel says so. Claude Code is one of these, so the panel links to claude.ai.
- If a check fails, the last numbers stay visible with a warning and the time they were read.
- Antigravity counts Claude and GPT models against one shared limit, so they appear together.
- Antigravity leaves banked resets out of its reply when there are none. Reading them is based on the field names in the CLI and has not been tested with a real one.
- The Claude query is not a documented interface, so a Claude Code update could break it.

## Privacy

The app never reads, stores or sends your credentials. From `claude auth status` and `~/.claude.json`, which also hold account details, it uses only the plan and an organization id to check that both belong to the same account. The CLIs use their own sign-ins and talk to their own services. There is no analytics, and usage numbers stay in memory.

## Settings

The gear menu has Launch at login, Show lowest % in menu bar, and Quit. If the menu bar is full and the icon is hidden, open the app again from Finder or Spotlight to show the panel.

To check a machine from the terminal:

```bash
/Applications/AIUsageMonitor.app/Contents/MacOS/AIUsageMonitor --print
```

## Build from source

Needs only the Xcode Command Line Tools.

```bash
swift run CoreChecks        # parser and formatting checks
./scripts/build-app.sh      # builds dist/AIUsageMonitor.app and the release zip
```
