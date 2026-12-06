#!/bin/bash
set -euo pipefail
APP_PATH="${1:?Usage: demo-mac.sh /path/FileTriage.app /path/output.mov [seconds]}"
OUTPUT_PATH="${2:?Usage: demo-mac.sh /path/FileTriage.app /path/output.mov [seconds]}"
DURATION="${3:-90}"
[[ -d "$APP_PATH" ]] || { echo "App not found: $APP_PATH" >&2; exit 1; }
[[ "$DURATION" =~ ^[0-9]+$ ]] && (( DURATION >= 30 && DURATION <= 180 )) || { echo "Duration must be 30-180 seconds." >&2; exit 1; }
open "$APP_PATH"
sleep 3
osascript Scripts/demo-mac.applescript >"$RUNNER_TEMP/filetriage-demo-actions.log" 2>&1 &
AUTOMATION_PID=$!
screencapture -v -V "$DURATION" -t mov "$OUTPUT_PATH" >"$RUNNER_TEMP/filetriage-capture.log" 2>&1 &
CAPTURE_PID=$!
if ! wait "$CAPTURE_PID"; then
  echo "Screen recording failed. Capture and automation logs follow:" >&2
  cat "$RUNNER_TEMP/filetriage-capture.log" "$RUNNER_TEMP/filetriage-demo-actions.log" >&2
  kill "$AUTOMATION_PID" 2>/dev/null || true
  wait "$AUTOMATION_PID" 2>/dev/null || true
  exit 1
fi
wait "$AUTOMATION_PID" || { cat "$RUNNER_TEMP/filetriage-demo-actions.log" >&2; exit 1; }
test -s "$OUTPUT_PATH"
