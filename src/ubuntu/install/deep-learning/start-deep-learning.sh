#!/usr/bin/env bash

set -Eeuo pipefail
umask 077

APP="/opt/skylus/deep-learning"
VENV="$APP/venv"

# Support root-enabled desktop sessions while keeping
# JupyterLab and Chrome unprivileged.
if [[ "$(id -u)" -eq 0 ]]; then
    APP_USER="$(getent passwd 1000 | cut -d: -f1)"

    if [[ -z "$APP_USER" ]]; then
        echo "Workspace application user not found." >&2
        exit 1
    fi

    exec runuser -u "$APP_USER" -- env \
        HOME=/home/kasm-user \
        DISPLAY="${DISPLAY:-:1}" \
        XAUTHORITY="${XAUTHORITY:-/home/kasm-user/.Xauthority}" \
        /usr/local/bin/start-deep-learning "$@"
fi

export PATH="$VENV/bin:$PATH"
export PIP_NO_CACHE_DIR=1
export PYTHONUNBUFFERED=1
export PYTHONDONTWRITEBYTECODE=1

export no_proxy="localhost,127.0.0.1,::1${no_proxy:+,$no_proxy}"
export NO_PROXY="$no_proxy"

LAB="$HOME/deep-learning-Lab"
STATE="$HOME/.local/state/skylus-deep-learning"
RUNTIME="$STATE/runtime"

PORT=8888

mkdir -p \
    "$LAB/Notebooks" \
    "$LAB/Projects" \
    "$LAB/Datasets" \
    "$STATE" \
    "$RUNTIME"

chmod 700 "$STATE" "$RUNTIME"

# Seed course material without overwriting user work.
cp -an "$APP/notebooks/." "$LAB/Notebooks/"
cp -n "$APP/docs/GETTING_STARTED.md" "$LAB/" || true

# Serialize launcher requests.
exec 9>"$STATE/launcher.lock"
flock -w 120 9

TOKEN_FILE="$STATE/token"
PID_FILE="$STATE/jupyter.pid"
LOG_FILE="$STATE/jupyter.log"

server_ready() {
    [[ -s "$TOKEN_FILE" ]] || return 1

    local token
    token="$(cat "$TOKEN_FILE")"

    curl --noproxy '*' \
        --silent \
        --fail \
        --max-time 3 \
        --header "Authorization: token $token" \
        "http://127.0.0.1:$PORT/api/status" \
        >/dev/null 2>&1
}

if ! server_ready; then

    TOKEN="$(openssl rand -hex 32)"

    printf '%s\n' "$TOKEN" > "$TOKEN_FILE"

    export JUPYTER_TOKEN="$TOKEN"
    export JUPYTER_RUNTIME_DIR="$RUNTIME"

    echo "Starting Deep Learning & Computer Vision JupyterLab"

    nohup "$VENV/bin/jupyter" lab \
        --ServerApp.ip=127.0.0.1 \
        --ServerApp.port="$PORT" \
        --ServerApp.port_retries=0 \
        --ServerApp.open_browser=False \
        --ServerApp.allow_remote_access=False \
        --ServerApp.root_dir="$LAB" \
        >"$LOG_FILE" 2>&1 \
        </dev/null 9>&- &

    PID=$!

    printf '%s\n' "$PID" > "$PID_FILE"

    READY=false

    for attempt in $(seq 1 90); do

        if ! kill -0 "$PID" 2>/dev/null; then
            echo "JupyterLab startup failed. See $LOG_FILE" >&2
            exit 1
        fi

        if server_ready; then
            READY=true
            break
        fi

        sleep 1

    done

    if [[ "$READY" != true ]]; then
        echo "JupyterLab startup timed out." >&2
        kill "$PID" 2>/dev/null || true
        exit 1
    fi

fi

TOKEN="$(cat "$TOKEN_FILE")"

URL="http://127.0.0.1:$PORT/lab/tree/Notebooks?token=$TOKEN"

# Release launcher lock before opening the browser.
flock -u 9
exec 9>&-

# Reuse the browser profile for subsequent launches.
exec google-chrome \
    --no-first-run \
    --no-default-browser-check \
    --disable-session-crashed-bubble \
    --disable-sync \
    --start-maximized \
    --user-data-dir="$STATE/chrome" \
    --app="$URL"

