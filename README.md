# AI Usage Monitor

A macOS menu bar app that shows how much of your Codex, Claude and Gemini (Antigravity) limits is left. Click the gauge icon to see, for each limit:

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
| Claude | [Claude Code](https://code.claude.com/docs/en/setup), signed in with a subscription | `claude -p`, control request `get_usage` |
| Gemini | [Antigravity CLI](https://antigravity.google/docs/cli/reference/) with `agy usage` | `agy usage --json` |

These are account queries, like typing `/usage` or `/status`. No prompt is sent to a model, so checking does not use up your limits. The app checks every 5 minutes, and when you open the panel.

Good to know:

- Claude Code does not report banked resets, so the panel links to claude.ai for those.
- Antigravity leaves banked resets out of its reply when there are none. Reading them is based on the field names in the CLI and has not been tested with a real one.
- The Claude query is not a documented interface, so a Claude Code update could break it.

## Privacy

The app never reads, stores or sends your credentials. The CLIs use their own sign-ins and talk to their own services. There is no analytics, and usage numbers stay in memory.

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
