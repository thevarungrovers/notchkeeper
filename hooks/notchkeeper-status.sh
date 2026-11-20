#!/usr/bin/env bash
# Notchkeeper status hook for Claude Code.
#
# Usage: notchkeeper-status.sh <working|needs_you|error|done|clear>
#
# Reads the Claude Code hook payload from stdin and writes one JSON status
# file per session to ~/.notchkeeper/status/. "clear" deletes the session's
# file. Prints nothing and always exits 0, so it never blocks the agent or
# answers a permission prompt.
set -u

STATE="${1:-}"
DIR="$HOME/.notchkeeper/status"

INPUT="$(cat 2>/dev/null || true)"

command -v jq >/dev/null 2>&1 || exit 0

SESSION_ID="$(printf '%s' "$INPUT" | jq -r '.session_id // empty' 2>/dev/null)"
[ -n "$SESSION_ID" ] || exit 0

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

CWD="$(printf '%s' "$INPUT" | jq -r '.cwd // empty' 2>/dev/null)"
# Notification has "message"; PermissionRequest has the tool; StopFailure has the error.
MESSAGE="$(printf '%s' "$INPUT" | jq -r '
    if (.message // "") != "" then .message
    elif .hook_event_name == "PermissionRequest" then
        if .tool_name == "Bash" and (.tool_input.command // "") != ""
        then "Allow Bash: " + (.tool_input.command | gsub("\\s+"; " "))
        else "Allow " + (.tool_name // "a tool") end
    elif .hook_event_name == "StopFailure" then
        (.last_assistant_message // "") as $m
        | if $m != "" then $m else "API error: " + (.error // "unknown") end
    else empty end
' 2>/dev/null)"

# Some events omit cwd; keep the one from the session's previous status file.
if [ -z "$CWD" ] && [ -f "$FILE" ]; then
    CWD="$(jq -r '.cwd // empty' "$FILE" 2>/dev/null)"
fi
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
PREVIOUS_TITLE=""
[ -f "$FILE" ] && PREVIOUS_TITLE="$(jq -r '.title // empty' "$FILE" 2>/dev/null)"
EVENT="$(printf '%s' "$INPUT" | jq -r '.hook_event_name // empty' 2>/dev/null)"
TRANSCRIPT="$(printf '%s' "$INPUT" | jq -r '.transcript_path // empty' 2>/dev/null)"
if [ "$EVENT" = "PostToolUse" ] && [ -n "$PREVIOUS_TITLE" ]; then
    # Runs after every tool call; the other events keep the title fresh.
    TITLE="$PREVIOUS_TITLE"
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
[ -n "$TITLE" ] || TITLE="$PREVIOUS_TITLE"

# When the current turn started: reset when you send a prompt, then carried
# through tool calls and permission prompts so the app can show how long
# Claude has been working. "ts" stays the time of the latest activity.
STARTED=""
if [ "$EVENT" != "UserPromptSubmit" ] && [ -f "$FILE" ]; then
    STARTED="$(jq -r '.started // empty' "$FILE" 2>/dev/null)"
fi
case "$STARTED" in ''|*[!0-9]*) STARTED="$TS" ;; esac

# Write atomically: temp file in the same directory, then rename.
TMP="$(mktemp "$DIR/.tmp.XXXXXX" 2>/dev/null)" || exit 0
if jq -n \
    --arg state "$STATE" \
    --arg cwd "$CWD" \
    --arg project "$PROJECT" \
    --arg message "$MESSAGE" \
    --arg title "$TITLE" \
    --argjson ts "$TS" \
    --argjson started "$STARTED" \
    '{state: $state, cwd: $cwd, project: $project, title: $title, message: $message, ts: $ts, started: $started}' \
    > "$TMP" 2>/dev/null; then
    mv -f "$TMP" "$FILE" 2>/dev/null
else
    rm -f "$TMP"
fi

exit 0
