#!/bin/bash
set -euo pipefail
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
APP="$ROOT/.build/CallTock.app"
EXECUTABLE="$APP/Contents/MacOS/CallTock"
if [ ! -x "$APP/Contents/MacOS/CallTock" ]; then
    printf '%s\n' "CallTock.app is missing. Run 'make package' first." >&2
    exit 1
fi

# Avoid leaving an older menu bar instance visible after rebuilding.
if pgrep -x CallTock >/dev/null 2>&1; then
    printf '%s\n' "Stopping the existing CallTock instance..."
    pkill -x CallTock
    attempts=0
    while pgrep -x CallTock >/dev/null 2>&1; do
        attempts=$((attempts + 1))
        if [ "$attempts" -ge 20 ]; then
            printf '%s\n' "CallTock is still running; quit it before launching the new build." >&2
            exit 1
        fi
        sleep 0.1
    done
fi

if [ -f "$ROOT/.env" ]; then
    OAUTH_CLIENT_ID=$(sed -n 's/^[[:space:]]*OAUTH_CLIENT_ID[[:space:]]*=[[:space:]]*//p' "$ROOT/.env" | head -n 1)
    case "$OAUTH_CLIENT_ID" in
        \"*\") OAUTH_CLIENT_ID=${OAUTH_CLIENT_ID#\"}; OAUTH_CLIENT_ID=${OAUTH_CLIENT_ID%\"} ;;
        \'*\') OAUTH_CLIENT_ID=${OAUTH_CLIENT_ID#\'}; OAUTH_CLIENT_ID=${OAUTH_CLIENT_ID%\'} ;;
    esac
    export OAUTH_CLIENT_ID
fi

LOG_DIR="$HOME/Library/Logs/CallTock"
REPORT_DIR="$HOME/Library/Logs/DiagnosticReports"
mkdir -p "$LOG_DIR"
chmod 700 "$LOG_DIR"
before_reports=$(mktemp "${TMPDIR:-/tmp}/calltock-reports.XXXXXX")
trap 'rm -f "$before_reports"' EXIT
if [ -d "$REPORT_DIR" ]; then
    find "$REPORT_DIR" -maxdepth 1 -type f -name 'CallTock-*.ips' -print > "$before_reports"
fi

printf '%s\n' "Starting CallTock; crash reports will be copied to $LOG_DIR."
"$EXECUTABLE" &
app_pid=$!
set +e
wait "$app_pid"
app_status=$?
set -e

if [ "$app_status" -ne 0 ]; then
    crash_dir="$LOG_DIR/crash-reports"
    mkdir -p "$crash_dir"
    chmod 700 "$crash_dir"

    # macOS writes the .ips report shortly after the process exits.
    for attempt in {1..10}; do
        copied=0
        if [ -d "$REPORT_DIR" ]; then
            while IFS= read -r report; do
                [ -n "$report" ] || continue
                if ! grep -Fqx "$report" "$before_reports"; then
                    cp -p "$report" "$crash_dir/"
                    chmod 600 "$crash_dir/$(basename "$report")"
                    printf 'Saved crash report: %s/%s\n' "$crash_dir" "$(basename "$report")"
                    copied=1
                fi
            done < <(find "$REPORT_DIR" -maxdepth 1 -type f -name 'CallTock-*.ips' -print)
        fi
        [ "$copied" -eq 1 ] && break
        sleep 1
    done
fi

exit "$app_status"
