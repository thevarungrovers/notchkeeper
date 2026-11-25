# Notchkeeper

Notchkeeper turns the MacBook notch into a Dynamic Island for coding-agent
sessions. It shows, at a glance, which Claude Code sessions are working,
which are finished, and which are waiting on you — without you switching
windows or alt-tabbing through terminals.

- **Collapsed**: a black shape over the notch with a small "ear" on the right
  showing a status dot for the most urgent state. With no sessions it is
  invisible.
- **Expanded** (hover over the notch): a panel listing every session with its
  name, project folder, status, message, and age. Click a row to jump to that
  session's tab; click the × to dismiss a finished or waiting session.
- When a session starts **waiting for you** or **fails**, Notchkeeper plays a
  sound and auto-expands for a few seconds. When one **finishes**, it plays a
  softer sound. Sessions with no terminal, such as `claude -p` runs from
  scripts, stay silent and are labelled "Background run". To silence one session, hover its row and click the
  bell; to silence everything, click the speaker at the top left of the
  opened notch.
- **Do Not Disturb** holds back the sounds and the opening by itself, for a
  while or at set times. See [Do Not Disturb](#do-not-disturb).
- **Settings window**: open the app from Finder or Spotlight, or choose
  Settings… from the menu bar icon. It has five tabs:

  | Tab | What's on it |
  |---|---|
  | General | Open at login, the menu bar icon, update checks, Quit |
  | Notch | Show on, the pill's size, opening by itself, sessions shown before scrolling |
  | Alerts | Do Not Disturb and quiet hours, sounds |
  | Sessions | The idle timeout, clearing sessions, what the dot means |
  | Agents | Connecting Claude Code |

  Until Claude Code is connected, Settings opens on Agents.

| Dot | State | Meaning |
|---|---|---|
| Amber, glowing | `needs_you` | Waiting for a permission or an answer |
| Red | `error` | The turn stopped because of an API error |
| Green | `done` | Finished, your turn |
| Blue, pulsing | `working` | Claude is running |
| Grey | idle | Working, but no activity for a while (shown by the app, not written by hooks) |

The ear dot shows the most urgent state across all sessions, in the order
above. A green ear dot pulses while other sessions are still working.

## How it works

Claude Code [hooks](https://code.claude.com/docs/en/hooks) call a small shell
script that writes one JSON file per session to `~/.notchkeeper/status/`:

```json
{
  "state": "working | needs_you | error | done",
  "cwd": "/path/to/project",
  "project": "project",
  "title": "optional session name, shown as the row's bold line",
  "message": "optional message shown when waiting",
  "ts": 1700000000,
  "started": 1700000000,
  "agent": "claude-code"
}
```

`ts` is the latest activity, in Unix seconds. `started` is when the current
turn began, used to show how long a working session has been running; it's
optional and defaults to `ts`. `agent` names the coding agent: `claude-code`
(the default when it's missing), `codex`, `cursor`, or any other name. Once
sessions from more than one agent are listed, each row shows which: the icon
of that agent's app when it's installed on your Mac (Claude for Claude Code,
ChatGPT or Codex for Codex, Cursor for Cursor), otherwise a system symbol
(✦ `sparkle` for Claude Code, `curlybraces` for Codex, `cursorarrow.rays`
for Cursor), and for any other agent its name. Notchkeeper ships no logos;
the icons come from the apps you have.

The hook also records where the session runs, so clicking its row can jump
back to it: `terminal_app` (the app's bundle identifier), `tty` (the terminal
device, such as `/dev/ttys003`), and for cmux, `cmux_workspace` and
`cmux_surface`. All are optional.

| Terminal | Clicking a row |
|---|---|
| cmux | Selects the session's workspace and pane |
| iTerm2, Terminal | Selects the session's tab; macOS asks once whether Notchkeeper may control the app |
| Anything else | Brings that app to the front |

macOS ties that permission to the app's signature, and Notchkeeper is
ad-hoc signed, so after each rebuild macOS asks again.

When a status file has no terminal details (the session hasn't run a hook
since an update, or another tool wrote it), Notchkeeper finds the session's
Claude Code process instead: the one started with the session's ID, or else
the only one running in the session's folder. That process's terminal device
then leads to the right cmux pane or iTerm2 / Terminal tab.

The app polls that directory once a second, so anything that writes these
files works — other coding agents can integrate by writing the same format.
Files older than 12 hours are treated as dead sessions and deleted.

A session closed without a clean exit (terminal tab closed, process killed,
Mac restarted) never sends `SessionEnd`. Every 30 seconds Notchkeeper looks
for each session's Claude Code process, by the session's ID in its arguments
or by its folder, and removes the session after two checks in a row find
none. This applies only to status written by Notchkeeper's own hook, which
records a `tty` field; anything else keeps the 12-hour cleanup.

| Hook event | State written |
|---|---|
| `UserPromptSubmit` | `working` |
| `PostToolUse` | `working` (resets after you approve a permission) |
| `PermissionRequest` | `needs_you`, the moment a permission prompt opens |
| `Notification` (`permission_prompt`, `elicitation_dialog`) | `needs_you` (questions, and a fallback for permissions) |
| `Stop` | `done` |
| `StopFailure` | `error` (API errors such as rate limits) |
| `SessionEnd` | file deleted |

The hook script prints nothing and always exits 0, so it never answers a
permission prompt or blocks Claude Code.

Each row is titled with the session's name from Claude Code, the one shown in
`/resume` (or the name you gave it with `/rename`). The hook reads it from the
end of the session's transcript; sessions without a name yet show the project
folder instead.

Claude Code sends no hook when you interrupt a turn with Esc, so such a
session would stay "working" forever. Instead, the app shows a working
session with no activity for 10 minutes (adjustable in Settings) as idle.

## Codex and Cursor

The same hook script reports for them, with the agent's name as its second
argument. Each keeps its hooks in its own file, backed up before every
change like Claude Code's:

| Agent | Hooks file | Hook event → state |
|---|---|---|
| Codex | `~/.codex/hooks.json` | `UserPromptSubmit` → `working` (new turn), `PostToolUse` → `working`, `PermissionRequest` → `needs_you`, `Stop` → `done`, `SessionEnd` → removed |
| Cursor | `~/.cursor/hooks.json` | `beforeSubmitPrompt` → `working` (new turn), `preToolUse` → `needs_you` once it has waited 2 seconds, `postToolUse` and `postToolUseFailure` → `working`, `stop` → `done`, or `error` when its status says so, `sessionEnd` → removed |

- **Codex** runs a new or changed hook only once you trust it: after
  connecting or updating, type `/hooks` in Codex and trust Notchkeeper's.
  Notchkeeper doesn't touch Codex's `notify` setting.
- **Cursor** has no hook for "waiting for your approval", only one for "about
  to use a tool" and "done with it". So a tool that hasn't finished 2
  seconds after that turns the session amber: the status file says
  `"pending": true`, and the app shows it as working until then. Quick
  allow-listed tools never show it, but a long command that needed no
  approval (a test run, a build) turns amber and plays the "needs you"
  sound too; Cursor has no hook that would tell the two apart. Cursor waits for a reply to both hooks; the script
  answers `{"continue":true}` and `{}`, which leave every decision to Cursor
  and to you. With `cursor-agent -p`, Cursor sends no prompt or stop hooks,
  so such runs show as working until they end. A chat in the editor has no
  terminal, so clicking its row brings Cursor forward.
- The check that removes a session whose process has quit covers Claude Code
  and Cursor's CLI, which sends nothing when quit with Ctrl-C; a Cursor
  session counts as running while a `cursor-agent` process is on its
  terminal. Codex sessions and Cursor editor chats go when they end, or
  after 12 hours.

## More than one screen

With a second monitor connected, the Notch tab in Settings shows **Show on**:

| Option | Where it appears |
|---|---|
| Built-in notch (default) | The Mac's notch. Offered only while a screen with a notch is connected. |
| Primary display | The screen with the menu bar, set in System Settings → Displays. Offered only when that screen has no notch. |
| Follow the mouse | Whichever screen the pointer is on; it moves once the pointer rests there, and only while closed |

When the primary display is the one with the notch, Primary display would
mean the same screen as Built-in notch, so only Built-in notch and Follow the
mouse are offered. With the lid closed, or on a Mac without a notch, Built-in
notch isn't offered and the primary display is used; the saved choice comes
back on its own when the notch does.

On a screen without a notch, Notchkeeper draws a black tab at the top edge,
the height of the menu bar, in place of the notch. Whenever that tab can
appear, the Notch tab also shows **Pill**, to change its closed width, closed
height and opened width. Its opened height follows "Sessions shown before
scrolling". On a screen with a notch, the size follows the hardware
and can't be changed. While Settings is open on the Notch tab, the pill shows
on every screen without a notch, so each change shows right away; dragging
the opened width opens it.

## Screen sharing

The notch is left out of screen sharing, recordings and screenshots wherever
macOS honors an app's request to be, so session names don't show in a
meeting. It stays on your own screen as usual.

## Do Not Disturb

While Do Not Disturb is on, Notchkeeper plays no sounds and doesn't open by
itself, failures included. The dot keeps showing each session's state, with a
small moon beside it, and the menu bar icon turns into a moon.

- **For a while**: from the menu bar icon's **Do Not Disturb** menu, or
  **Turn On** in Settings → Alerts: for 1 hour, until 9:00 the next morning, or until
  you turn it off. The moon at the top left of the opened notch turns it on
  until you turn it off, or turns it off.
- **Quiet hours**: in Settings → Alerts, add as many ranges as you like, each with its
  own days and times, such as 12:00–13:00 on weekdays. A range that ends at or
  before its start runs into the next day (22:00–08:00).

It's on whenever a timer or quiet hours say so. Turning it off ends the timer
and skips the rest of the current quiet hours; the next ones apply as usual.
This is Notchkeeper's own setting: macOS Focus doesn't let other apps read it
without an entitlement Apple grants only to signed apps.

## Requirements

- macOS 14 or later (best on a MacBook with a notch; on other screens it
  falls back to a small pill under the menu bar)
- Xcode Command Line Tools (`xcode-select --install`) — no Xcode needed
- [`jq`](https://jqlang.org) for the hook script. macOS 15 and later include
  it; on macOS 14, `brew install jq`. Settings warns you if it's missing.
- Claude Code (or any agent that writes the status files)

## Setup

1. **Build the app**

   ```sh
   ./build.sh
   ```

   This produces `build/Notchkeeper.app` (ad-hoc signed). Move it to
   `/Applications` and open it. The Settings window opens, and a small icon
   appears in the menu bar.

2. **Connect Claude Code**: Settings opens on the **Agents** tab; click
   **Connect**. This installs the hook script in `~/.notchkeeper/hooks` and adds
   the hooks from [`hooks/settings-snippet.json`](hooks/settings-snippet.json)
   to `~/.claude/settings.json`. Your other hooks and settings are kept, and
   the file is backed up next to itself first
   (`settings.json.notchkeeper-backup-<date>`). Only Notchkeeper's hook
   entries change; the file keeps its key order and layout (this uses `jq`;
   without it, the file is rewritten with its keys sorted). Then restart any
   Claude Code sessions that are already running; sessions load hooks when
   they start.

   After updating Notchkeeper, Settings shows **Update** if the hooks
   changed. **Disconnect** removes everything Connect added.

   **Codex and Cursor** connect the same way, from their own cards on the
   Agents tab. See [Codex and Cursor](#codex-and-cursor).

3. **Try it**: start a Claude Code session and give it a prompt. A blue dot
   should appear in the notch ear. You can also fake a session by hand:

   ```sh
   echo '{"state":"needs_you","cwd":"/tmp/demo-project","project":"demo-project","message":"Permission needed","ts":'$(date +%s)'}' \
     > ~/.notchkeeper/status/test.json
   ```

   Remove it with `rm ~/.notchkeeper/status/test.json`.

To start Notchkeeper at login, turn on **Open at login** in Settings or in the
menu bar menu. Opening the app again while it runs brings up Settings; it
stays hidden when macOS starts it at login.

## Tweaking

Sounds, auto-expand, the idle timeout, the visible row count and open-at-login
are in the Settings window. Everything else is small and in one place:

- **Colors and sizes** — `Sources/Notchkeeper/NotchView.swift`, the
  `NotchStyle` enum: state colors, ear width, expanded width, row height,
  corner radius.
- **Setting defaults** — `Sources/Notchkeeper/AppSettings.swift`. Values are
  saved with `defaults` under `app.notchkeeper`; reset them with
  `defaults delete app.notchkeeper`.
- **Terminal apps** — `Sources/Notchkeeper/TerminalActivator.swift`. Clicking
  a row selects the session's exact tab in cmux, iTerm2 and Terminal, and
  brings forward the app the session runs in for any other terminal or editor.
  The `fallbackBundleIdentifiers` list is used when the hook didn't record the
  app.
- **Polling, expansion timing, dead-session age** — `StatusStore.swift`
  (`maxAge`, refresh interval) and `NotchController.swift` (hover poll,
  collapse delay, auto-expand hold).

## Updates

Once a day, Notchkeeper checks the GitHub repository it was built from for a
newer version tag (`v1.2.3`). `build.sh` records that repository from your
git remote when it builds the app. The check runs `git ls-remote --tags`, so
it only reads tag names and downloads no code. It tries anonymous HTTPS
first, which works for a public repository, then your git remote, which works
for a private one through your SSH key. It never asks for a password and
stays quiet when it can't connect.

When a newer version exists, Settings shows it with the update steps, and the
menu bar menu gets a "Version … Available" item. Turn the check off with
**Check for updates** in Settings.

## Testing

```sh
./test.sh
```

The tests use Swift Testing and run with only the Command Line Tools;
`test.sh` points the compiler at Swift Testing's macro plugin, which it
doesn't find on its own without Xcode. They cover:

- **The hook script**, run the way Claude Code runs it, with `HOME` pointed at
  a temporary folder: states, messages, titles, turn timing, terminal fields,
  and bad input.
- **Connect, Update and Disconnect**, against throwaway home folders, so your
  real `~/.claude/settings.json` is never touched.
- **The status list**: sorting, idle detection and cleanup.
- **Update checks**, against a local git repository instead of GitHub.
- **Time labels and terminal-tab helpers.**

## Versioning

The version lives in the [`VERSION`](VERSION) file, and `build.sh` writes it
into the app, where it shows in Settings and in Finder's Get Info. The build
number is the git commit count. To release a version:

1. Update `VERSION` and add a section to [`CHANGELOG.md`](CHANGELOG.md).
2. Commit, then tag the commit: `git tag v0.3.0 && git push --tags`.

## Uninstall

In Settings, click **Disconnect** and turn off **Open at login**. Then:

```sh
rm -rf ~/.notchkeeper
rm -rf /Applications/Notchkeeper.app
defaults delete app.notchkeeper
```

## License

[MIT](LICENSE)
