# Changelog

Notchkeeper uses [semantic versioning](https://semver.org): the middle number
goes up for new features, the last number for fixes.

## 0.17.1

- An agent's badge is its app's icon, or, when that app isn't installed,
  its short name (Claude, Codex, Cursor) instead of the full one.

## 0.17.0

- **Codex and Cursor**: Settings → Agents has a card per agent (Claude
  Code, Codex, Cursor) to connect, update or disconnect its hooks. The hook
  script is shared and stays installed while any agent uses it.
- When sessions come from more than one agent, each row shows which: the
  icon of that agent's app when installed, otherwise its name.
- Cursor's waits for approval show after 2 seconds; a long command that
  needed no approval shows the same, as Cursor has no hook to tell them
  apart.
- A Cursor CLI session quit with Ctrl-C is removed once no `cursor-agent`
  runs on its terminal.
- Only failures show under an agent's card.

## 0.16.0

- **"+N more"** under a session list that scrolls, counting the rows still
  below; amber when one of them needs you, gone once the last row shows.
- The opened notch's header shows a count and a dot per state, two to a
  row, in place of a sentence that got cut off.
- **Live pill preview**: while Settings is open on the Notch tab, the pill
  shows on every screen without a notch and follows the sliders; dragging
  the opened width opens it.
- Sessions without a terminal (`claude -p` from scripts) are labelled
  "Background run", and no longer called possibly interrupted when idle.

## 0.15.0

- **Redesigned Settings**: five tabs along the top (General, Notch, Alerts,
  Sessions, Agents), each fitting without scrolling; the window takes each
  tab's height.
  - Shorter text throughout; the Do Not Disturb explanation sits behind an
    info button.
  - Settings opens on Agents, with one Connect button, until Claude Code is
    connected.
  - Each sound has a play button.
  - Removed Open Status Folder and Check Again (the Agents tab re-checks the
    connection each time it opens).

## 0.14.0

- The notch is left out of screen sharing, recordings and screenshots, so
  session names don't show in a meeting. It stays on your own screen as
  usual.

## 0.13.0

- **Do Not Disturb**: no sounds and no opening by itself, failures
  included; the dot still shows each session's state, with a small moon
  beside it, and the menu bar icon turns into a moon.
  - Turn it on for 1 hour, until 9:00 the next morning, or until you turn
    it off, from the menu bar icon's Do Not Disturb menu or from Settings.
    The moon in the opened notch turns it on or off.
  - Quiet hours in Settings turn it on at set times: as many ranges as you
    like, each with its own days and times, including overnight ones.
  - Turning it off ends the timer and skips the rest of the current quiet
    hours.
- The opened notch no longer shows the "Notchkeeper" title, so the speaker
  and moon buttons stay clear of the camera housing.

## 0.12.0

- Choose where the notch appears when more than one screen is connected.
  Settings shows **Show on** as boxes side by side: Built-in notch (the
  Mac's notch), Primary display (the screen with the menu bar) and Follow
  the mouse (the screen the pointer rests on). Only the options that make
  sense are offered: Built-in notch needs a screen with a notch, and
  Primary display is left out when it's the notched screen. A choice that's
  hidden, such as Built-in notch with the lid closed, comes back on its own.
- On a screen without a notch, Notchkeeper draws a black pill at the top
  edge. Settings shows **Pill** to change its closed width, closed height
  (matches the menu bar by default) and opened width, with a live preview.

## 0.11.0

- A speaker button next to "Notchkeeper" in the opened notch mutes all
  sounds, and shows a crossed-out speaker while they're off. It's the same
  switch as Play sounds in Settings.

## 0.10.1

- Connect, Update Connection and Disconnect keep `settings.json` as you laid
  it out: same key order, same two-space style, events in the same place.
  Only Notchkeeper's hook entries change. This uses `jq`, included with
  macOS 15 and later; without it, the file is written as before.

## 0.10.0

- Mute one session from its row: hovering a row shows a bell next to the ×;
  click it to silence that session. A muted session keeps a crossed-out bell
  and still appears and expands the notch. Mutes are remembered while the
  session lasts and forgotten when it ends.

## 0.9.0

- Sessions whose Claude Code has quit without a clean exit (terminal tab
  closed, process killed, Mac restarted) disappear within about a minute,
  instead of staying for 12 hours. Every 30 seconds Notchkeeper looks for each
  session's Claude Code process, by the session's ID or by its folder, and
  removes a session after two checks in a row find none.
- Only status written by the current hook is checked; older status and
  status from other tools keep the 12-hour cleanup.

## 0.8.2

- Opening and closing the notch is smooth. The shape's size, corner radius
  and position follow one spring animation, and its content is clipped to the
  shape, so rows no longer appear outside it while it grows or shrinks.

## 0.8.1

- Sessions with no terminal, such as `claude -p` runs from scripts, no longer
  play sounds. They still appear in the notch and still expand it when they
  need you or fail.

## 0.8.0

- Settings has a Quit Notchkeeper button.
- Show icon in menu bar, under General, hides or shows the menu bar icon.
  With it hidden, open Notchkeeper from Finder or Spotlight to get back to
  Settings.

## 0.7.1

- Clicking a session that hasn't run a hook since the update (so its status
  has no terminal details) now finds its tab too. Notchkeeper looks for the
  Claude Code process started with the session's ID, or else the only one
  running in the session's folder, and then finds the cmux pane, iTerm2 tab
  or Terminal tab on that process's terminal.
- Sessions with no terminal at all, such as `claude -p` runs from scripts,
  still just bring the terminal app forward.

## 0.7.0

- Clicking a session jumps to its exact tab: the workspace and pane in cmux,
  the tab in iTerm2 and Terminal. Other terminals and editors are brought to
  the front by the app the session actually runs in, instead of the first
  terminal found running.
- The hook records the terminal app, the terminal device and cmux's IDs, and
  now reads its input and previous status with one `jq` call each, so it's
  slightly faster than before.
- After updating, click Update Connection in Settings.

## 0.6.0

- Working sessions show how long Claude has been working on the current
  turn (45s, 4m, 1h 5m), counted from when you sent the prompt. Before, the
  time showed the last tool call and so nearly always read "now".
- Other states still show how long ago they happened.
- The hook records the turn's start as `started` in the status file. After
  updating, click Update Connection in Settings.

## 0.5.3

- Finished sessions no longer show "Finished, your turn"; the green dot says
  it. A finished session without a title is a single line.

## 0.5.2

- Working sessions show three animated dots, like a typing indicator,
  instead of the spinner.

## 0.5.1

- Working sessions show a small spinner next to the time instead of the
  "Working…" text. A working session without a title is a single line.
- The time column has a fixed width, so spinners line up.

## 0.5.0

- Each session shows its Claude Code title, the name you see in `/resume`,
  as the bold line, with the project folder and status below it. A name set
  with `/rename` wins over the generated one. Sessions without a title yet
  show the folder name as before.
- The hook reads only the end of the session's transcript and reuses the
  saved title after each tool call, so it stays fast on long sessions.
- After updating, click Update Connection in Settings to install the new
  hook script.

## 0.4.1

- Settings no longer shows when the last update check ran, only its result.

## 0.4.0

- Update notice: once a day, Notchkeeper checks the GitHub repository it was
  built from for a newer version tag. When one exists, Settings shows it with
  update steps and a What's New link, and the menu bar menu shows a
  "Version … Available" item. Turn it off with Check for updates in Settings.
- Works for private repositories through your SSH key, and for public ones
  without signing in. It never asks for a password and stays quiet when
  offline.

## 0.3.0

- Connect Claude Code from the Settings window: one button installs the hook
  script and adds Notchkeeper's hooks to `~/.claude/settings.json`, keeping
  your other hooks and backing the file up first. Update and Disconnect
  buttons appear when they apply.
- The app now carries the hook script and the hook list, so setup no longer
  needs the repo's `hooks/` folder or any manual JSON editing.
- Settings warns when `jq`, which the hook script needs, isn't installed.

## 0.2.0

- Settings window for sounds, auto-expand, the idle timeout, the number of
  visible sessions and open at login, with a check that the Claude Code hooks
  are connected. It opens when you launch the app yourself, and from
  Settings… in the menu bar menu.
- Open at Login, from Settings or the menu bar menu.
- Permission prompts turn the dot amber immediately, using the
  `PermissionRequest` hook.
- New red "failed" state for API errors, from the `StopFailure` hook.
- New grey "idle" state for working sessions with no activity, since
  interrupting with Esc sends no hook.

## 0.1.0

- First version: session status in the notch from Claude Code hooks,
  hover to expand, sounds, and a menu bar menu.
- The collapsed notch has a single ear on the right; its dot shows the most
  urgent state, and a green dot pulses while other sessions are still working.
- Shows up to 4 sessions before the list scrolls.
