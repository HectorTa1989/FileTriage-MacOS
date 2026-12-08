#!/bin/bash
set -euo pipefail
APP_PATH="${1:?Usage: demo-mac.sh /path/FileTriage.app /path/output.mov [seconds]}"
OUTPUT_PATH="${2:?Usage: demo-mac.sh /path/FileTriage.app /path/output.mov [seconds]}"
DURATION="${3:-90}"
[[ -d "$APP_PATH" ]] || { echo "App not found: $APP_PATH" >&2; exit 1; }
[[ "$DURATION" =~ ^[0-9]+$ ]] && (( DURATION >= 30 && DURATION <= 180 )) || { echo "Duration must be 30-180 seconds." >&2; exit 1; }
mkdir -p "$(dirname "$OUTPUT_PATH")" "${FILETRIAGE_SCREENSHOT_DIR:?}"
screencapture -x -v -V "$DURATION" "$OUTPUT_PATH" >"$RUNNER_TEMP/filetriage-capture.log" 2>&1 &
CAPTURE_PID=$!
sleep 2
open "$APP_PATH"
AUTOMATION_STATUS=0
osascript Scripts/demo-mac.applescript >"$RUNNER_TEMP/filetriage-demo-actions.log" 2>&1 || AUTOMATION_STATUS=$?
if ! wait "$CAPTURE_PID"; then
  echo "Screen recording failed. Capture and automation logs follow:" >&2
  cat "$RUNNER_TEMP/filetriage-capture.log" "$RUNNER_TEMP/filetriage-demo-actions.log" >&2
  exit 1
fi
cat "$RUNNER_TEMP/filetriage-demo-actions.log"
if (( AUTOMATION_STATUS != 0 )); then
  echo "Demo interaction failed; inspect the checkpoint screenshots." >&2
  exit "$AUTOMATION_STATUS"
fi
test -s "$OUTPUT_PATH"
for checkpoint in 01-launch 02-sample-plan 03-organize-confirmation 04-history-organized 05-recovery-review 06-recovered-history 07-pro-offer; do
  test -s "$FILETRIAGE_SCREENSHOT_DIR/$checkpoint.png" || { echo "Missing $checkpoint checkpoint" >&2; exit 1; }
done
if cmp -s "$FILETRIAGE_SCREENSHOT_DIR/02-sample-plan.png" "$FILETRIAGE_SCREENSHOT_DIR/04-history-organized.png"; then
  echo "Organize action did not change the screen." >&2
  exit 1
fi
if cmp -s "$FILETRIAGE_SCREENSHOT_DIR/04-history-organized.png" "$FILETRIAGE_SCREENSHOT_DIR/05-recovery-review.png"; then
  echo "Recovery review action did not change the screen." >&2
  exit 1
fi
if cmp -s "$FILETRIAGE_SCREENSHOT_DIR/05-recovery-review.png" "$FILETRIAGE_SCREENSHOT_DIR/06-recovered-history.png"; then
  echo "Recovery action did not change the screen." >&2
  exit 1
fi
if cmp -s "$FILETRIAGE_SCREENSHOT_DIR/06-recovered-history.png" "$FILETRIAGE_SCREENSHOT_DIR/07-pro-offer.png"; then
  echo "Pro offer action did not change the screen." >&2
  exit 1
fi
