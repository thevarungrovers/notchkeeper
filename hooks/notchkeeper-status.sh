#!/usr/bin/env bash
# Notchkeeper status hook for Claude Code, Codex and Cursor.
#
# Usage: notchkeeper-status.sh <state> [agent]
#   state: working, needs_you, error, done, clear, plus
#          prompt  a prompt was sent: working, and the turn's clock restarts
#          stop    Cursor's stop: error if its status says so, else done
#          ask     Cursor is about to use a tool, and may be asking you
#                  first: needs_you, marked "pending" so the app only shows
#                  it if nothing else happens within a couple of seconds
#   agent: claude-code (default), codex or cursor
#
# Reads the agent's hook payload from stdin and writes one JSON status file
# per session to ~/.notchkeeper/status/. "clear" deletes the session's file.
# Always exits 0 and prints nothing, except the replies Cursor requires,
# which decide nothing: it never blocks the agent or answers a permission
# prompt.
set -u

STATE="${1:-}"
AGENT="$(printf '%s' "${2:-claude-code}" | tr -cd 'a-z0-9-')"
DIR="$HOME/.notchkeeper/status"

# Cursor waits for a reply to these; answer before anything can fail. An
# empty reply to a tool leaves the decision to Cursor and to you.
if [ "$AGENT" = "cursor" ]; then
    case "$STATE" in
        prompt) printf '{"continue":true}\n' ;;
        ask) printf '{}\n' ;;
    esac
fi

INPUT="$(cat 2>/dev/null || true)"

command -v jq >/dev/null 2>&1 || exit 0

# Cursor names the session conversation_id and lists its folders instead of cwd.
SESSION_ID="" CWD="" EVENT="" TRANSCRIPT="" STOP_STATUS=""
eval "$(printf '%s' "$INPUT" | jq -r '@sh "SESSION_ID=\(.session_id // .conversation_id // "") CWD=\(.cwd // .workspace_roots[0]? // "") EVENT=\(.hook_event_name // "") TRANSCRIPT=\(.transcript_path // "") STOP_STATUS=\(.status // "")"' 2>/dev/null)"

NEW_TURN="" PENDING=false
case "$STATE" in
    prompt) STATE="working"; NEW_TURN=1 ;;
    ask) STATE="needs_you"; PENDING=true ;;
    stop) if [ "$STOP_STATUS" = "error" ]; then STATE="error"; else STATE="done"; fi ;;
esac

# Keep the file name safe even if the payload is odd.
SESSION_ID="$(printf '%s' "$SESSION_ID" | tr -cd 'A-Za-z0-9._-')"
[ -n "$SESSION_ID" ] || exit 0

FILE="$DIR/$SESSION_ID.json"

if [ "$STATE" = "clear" ]; then
    rm -f "$FILE"
    exit 0
fi

case "$STATE" in
    working|needs_you|error|done) ;;
    *) exit 0 ;;
esac

mkdir -p "$DIR" 2>/dev/null || exit 0

# What the previous hook run saved for this session.
PREV_CWD="" PREV_TITLE="" PREV_STARTED="" PREV_TTY=""
if [ -f "$FILE" ]; then
    eval "$(jq -r '@sh "PREV_CWD=\(.cwd // "") PREV_TITLE=\(.title // "") PREV_STARTED=\((.started // "") | tostring) PREV_TTY=\(.tty // "")"' "$FILE" 2>/dev/null)"
fi

# Notification has "message"; PermissionRequest has the tool; StopFailure has the error.
MESSAGE="$(printf '%s' "$INPUT" | jq -r '
    if (.message // "") != "" then .message
    elif .hook_event_name == "PermissionRequest" then
        if .tool_name == "Bash" and (.tool_input.command // "") != ""
        then "Allow Bash: " + (.tool_input.command | gsub("\\s+"; " "))
        elif (.tool_input.description // "") != "" then .tool_input.description
        else "Allow " + (.tool_name // "a tool") end
    elif .hook_event_name == "preToolUse" then
        (.tool_name // "a tool" | sub("^MCP:"; "MCP tool ")) as $tool
        | if (.tool_input.command // "") != ""
          then "Allow " + $tool + ": " + (.tool_input.command | gsub("\\s+"; " "))
          else "Allow " + $tool end
    elif .hook_event_name == "StopFailure" then
        (.last_assistant_message // "") as $m
        | if $m != "" then $m else "API error: " + (.error // "unknown") end
    else empty end
' 2>/dev/null)"

# Some events omit cwd; keep the one saved last time.
[ -n "$CWD" ] || CWD="$PREV_CWD"
PROJECT="$(basename "${CWD:-}" 2>/dev/null || true)"
TS="$(date +%s)"

# The session's title: a name set with /rename wins over the one Claude Code
# generates. Both are small records that Claude Code re-saves to the
# transcript as it goes, so only the last megabyte is read; reading a whole
# multi-megabyte transcript on every hook would slow Claude Code down. When
# no record is in that window, the title saved last time is kept (below).
# Matching the exact "type" field skips text that merely mentions it, and
# each line is parsed on its own so a line cut at the window's edge is skipped.
TITLE=""
if [ "$EVENT" = "PostToolUse" ] && [ -n "$PREV_TITLE" ]; then
    # Runs after every tool call; the other events keep the title fresh.
    TITLE="$PREV_TITLE"
elif [ -n "$TRANSCRIPT" ] && [ -f "$TRANSCRIPT" ]; then
    SIZE="$(stat -f%z "$TRANSCRIPT" 2>/dev/null || echo 0)"
    SKIP=$(( SIZE > 1048576 ? (SIZE - 1048576) / 65536 : 0 ))
    TITLE="$(dd if="$TRANSCRIPT" bs=65536 skip="$SKIP" 2>/dev/null \
        | grep -F -e '"type":"custom-title"' -e '"type":"ai-title"' | tail -n 20 \
        | jq -rRs '
            [split("\n")[] | fromjson? // empty] as $r
            | ($r | map(select(.type == "custom-title" and (.customTitle // "") != "")) | last | .customTitle)
              // ($r | map(select(.type == "ai-title" and (.aiTitle // "") != "")) | last | .aiTitle)
              // empty
        ' 2>/dev/null)"
fi
[ -n "$TITLE" ] || TITLE="$PREV_TITLE"

# When the current turn started: reset when you send a prompt, then carried
# through tool calls and permission prompts so the app can show how long
# Claude has been working. "ts" stays the time of the latest activity.
STARTED="$TS"
if [ "$EVENT" != "UserPromptSubmit" ] && [ -z "$NEW_TURN" ]; then
    case "$PREV_STARTED" in ''|*[!0-9]*) ;; *) STARTED="$PREV_STARTED" ;; esac
fi

# Where the session runs, so clicking its row can bring back that exact tab.
# The terminal app comes from the environment Claude Code inherited; the
# terminal device from the nearest ancestor process that has one (hooks
# themselves run without a terminal). It never changes, so it's looked up once.
TERMINAL_APP="$(printf '%s' "${__CFBundleIdentifier:-}" | tr -cd 'A-Za-z0-9.-')"
CMUX_WORKSPACE="$(printf '%s' "${CMUX_WORKSPACE_ID:-}" | tr -cd 'A-Za-z0-9-')"
CMUX_SURFACE="$(printf '%s' "${CMUX_SURFACE_ID:-${CMUX_PANEL_ID:-}}" | tr -cd 'A-Za-z0-9-')"
TTY_PATH="$PREV_TTY"
if [ -z "$TTY_PATH" ]; then
    pid=$$
    for _ in 1 2 3 4 5 6 7 8; do
        read -r parent tty_name <<<"$(ps -o ppid=,tty= -p "$pid" 2>/dev/null)" || break
        [ -n "${tty_name:-}" ] || break
        if [ "$tty_name" != "??" ]; then
            TTY_PATH="/dev/$tty_name"
            break
        fi
        pid="$parent"
        [ "${pid:-0}" -gt 1 ] || break
    done
fi

# Write atomically: temp file in the same directory, then rename. An editor
# agent such as Cursor has no terminal but isn't a background run either, so
# its tty is left out (null) rather than empty.
TMP="$(mktemp "$DIR/.tmp.XXXXXX" 2>/dev/null)" || exit 0
if jq -n \
    --arg state "$STATE" \
    --arg cwd "$CWD" \
    --arg project "$PROJECT" \
    --arg message "$MESSAGE" \
    --arg title "$TITLE" \
    --argjson ts "$TS" \
    --argjson started "$STARTED" \
    --arg terminal_app "$TERMINAL_APP" \
    --arg tty "$TTY_PATH" \
    --arg cmux_workspace "$CMUX_WORKSPACE" \
    --arg cmux_surface "$CMUX_SURFACE" \
    --arg agent "$AGENT" \
    --argjson pending "$PENDING" \
    '{state: $state, cwd: $cwd, project: $project, title: $title, message: $message,
      ts: $ts, started: $started, terminal_app: $terminal_app,
      tty: (if $tty == "" and $agent != "claude-code" then null else $tty end),
      cmux_workspace: $cmux_workspace, cmux_surface: $cmux_surface, agent: $agent,
      pending: $pending}' \
    > "$TMP" 2>/dev/null; then
    mv -f "$TMP" "$FILE" 2>/dev/null
else
    rm -f "$TMP"
fi

exit 0
