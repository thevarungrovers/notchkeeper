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

# Write atomically: temp file in the same directory, then rename.
TMP="$(mktemp "$DIR/.tmp.XXXXXX" 2>/dev/null)" || exit 0
if jq -n \
    --arg state "$STATE" \
    --arg cwd "$CWD" \
    --arg project "$PROJECT" \
    --arg message "$MESSAGE" \
    --argjson ts "$TS" \
    '{state: $state, cwd: $cwd, project: $project, message: $message, ts: $ts}' \
    > "$TMP" 2>/dev/null; then
    mv -f "$TMP" "$FILE" 2>/dev/null
else
    rm -f "$TMP"
fi

exit 0
