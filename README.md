# Notchkeeper

Notchkeeper turns the MacBook notch into a Dynamic Island for coding-agent
sessions. It shows, at a glance, which Claude Code sessions are working,
which are finished, and which are waiting on you — without you switching
windows or alt-tabbing through terminals.

- **Collapsed**: a black shape over the notch with a small "ear" on the right
  showing a status dot for the most urgent state. With no sessions it is
  invisible.
- **Expanded** (hover over the notch): a panel listing every session with its
  project name, status, message, and age. Click a row to bring your terminal
  to the front; click the × to dismiss a finished or waiting session.
- When a session starts **waiting for you**, Notchkeeper plays a sound and
  auto-expands for a few seconds. When one **finishes**, it plays a softer
  sound.

States, most urgent first: `needs_you` (amber), `done` (green), `working`
(blue, pulsing). The ear dot shows the most urgent state across all sessions;
a green ear dot pulses while other sessions are still working.

## How it works

Claude Code [hooks](https://code.claude.com/docs/en/hooks) call a small shell
script that writes one JSON file per session to `~/.notchkeeper/status/`:

```json
{
  "state": "working | needs_you | done",
  "cwd": "/path/to/project",
  "project": "project",
  "message": "optional message shown when waiting",
  "ts": 1700000000
}
```

The app polls that directory once a second, so anything that writes these
files works — other coding agents can integrate by writing the same format.
Files older than 12 hours are treated as dead sessions and deleted.

| Hook event | State written |
|---|---|
| `UserPromptSubmit` | `working` |
| `PostToolUse` | `working` (resets after you approve a permission) |
| `Notification` (`permission_prompt`, `elicitation_dialog`) | `needs_you` |
| `Stop` | `done` |
| `SessionEnd` | file deleted |

Note: Claude Code fires the `permission_prompt` notification roughly 6 seconds
after a permission prompt appears, so the amber state lags slightly.

## Requirements

- macOS 14 or later (best on a MacBook with a notch; on other screens it
  falls back to a small pill under the menu bar)
- Xcode Command Line Tools (`xcode-select --install`) — no Xcode needed
- [`jq`](https://jqlang.org) for the hook script (`brew install jq`)
- Claude Code (or any agent that writes the status files)

## Setup

1. **Build the app**

   ```sh
   ./build.sh
   ```

   This produces `build/Notchkeeper.app` (ad-hoc signed). Move it to
   `/Applications` and open it. A small icon appears in the menu bar with
   Clear/Quit actions.

2. **Install the hook script**

   ```sh
   mkdir -p ~/.notchkeeper/hooks
   cp hooks/notchkeeper-status.sh ~/.notchkeeper/hooks/
   chmod +x ~/.notchkeeper/hooks/notchkeeper-status.sh
   ```

3. **Wire up Claude Code hooks**

   Merge the contents of [`hooks/settings-snippet.json`](hooks/settings-snippet.json)
   into `~/.claude/settings.json` (create the `hooks` key if it doesn't
   exist). Back up your settings first.

4. **Try it**: start a Claude Code session and give it a prompt. A blue dot
   should appear in the notch ear. You can also fake a session by hand:

   ```sh
   echo '{"state":"needs_you","cwd":"/tmp/demo-project","project":"demo-project","message":"Permission needed","ts":'$(date +%s)'}' \
     > ~/.notchkeeper/status/test.json
   ```

   Remove it with `rm ~/.notchkeeper/status/test.json`.

To start Notchkeeper at login: System Settings → General → Login Items → add
Notchkeeper.

## Tweaking

Everything is small and in one place:

- **Colors and sizes** — `Sources/Notchkeeper/NotchView.swift`, the
  `NotchStyle` enum: state colors, ear width, expanded width, row height,
  visible row count, corner radius.
- **Sounds** — `Sources/Notchkeeper/StatusStore.swift`, the `Sounds` enum:
  set `enabled = false` to silence, or swap the sound names for any file name
  from `/System/Library/Sounds`.
- **Terminal apps** — `Sources/Notchkeeper/NotchController.swift`, the
  `TerminalActivator.bundleIdentifiers` list: clicking a session row activates
  the first of these apps that is running (Ghostty, iTerm2, Warp, VS Code,
  Cursor, Terminal by default).
- **Polling, expansion timing, dead-session age** — `StatusStore.swift`
  (`maxAge`, refresh interval) and `NotchController.swift` (hover poll,
  collapse delay, auto-expand hold).

## Uninstall

```sh
rm -rf ~/.notchkeeper
rm -rf /Applications/Notchkeeper.app
```

Then remove the Notchkeeper entries from the `hooks` section of
`~/.claude/settings.json`.

## License

[MIT](LICENSE)
