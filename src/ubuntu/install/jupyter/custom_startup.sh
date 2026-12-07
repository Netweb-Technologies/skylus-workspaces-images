#!/usr/bin/env bash

set -Eeuo pipefail
umask 077

START_COMMAND="google-chrome"
PGREP="chrome"

SESSION_DIR="/tmp/gpu-jupyter"
URL_FILE="${SESSION_DIR}/launch-url"

PROVISION_LOG="${SESSION_DIR}/provisioning.log"

PROVISION_PID=""
BROWSER_PID=""

DEFAULT_ARGS=(
    --start-maximized
    --no-first-run
    --no-default-browser-check
    --disable-session-crashed-bubble
    --disable-infobars
    --disable-pinch
    --disable-sync
    --disable-translate
    --overscroll-history-navigation=0
)

log()
{
    echo "[jupyter-workspace] $*"
}

######### Cleanup #########

cleanup()
{
    trap - EXIT INT TERM

    log "Stopping Jupyter workspace..."

    if [[ -n "${BROWSER_PID}" ]]; then

        kill "${BROWSER_PID}" 2>/dev/null || true

    fi

    # Terminate Chrome processes owned by the workspace user.
    pkill -TERM -u "$(id -u)" -x "${PGREP}" \
        2>/dev/null || true

    if [[ -n "${PROVISION_PID}" ]]; then

        kill "${PROVISION_PID}" 2>/dev/null || true
        wait "${PROVISION_PID}" 2>/dev/null || true

    fi

}

######### Kasm startup compatibility #########

options=$(getopt \
    -o gau: \
    -l go,assign,url: \
    -n "$0" -- "$@") || exit 1

eval set -- "${options}"

GO=""
ASSIGN=""
OPT_URL=""

while [[ "$1" != "--" ]]; do

    case "$1" in

        -g|--go)
            GO="true"
            shift
            ;;

        -a|--assign)
            ASSIGN="true"
            shift
            ;;

        -u|--url)
            OPT_URL="$2"
            shift 2
            ;;

        *)
            exit 1
            ;;

    esac

done

shift

######### Block external URL requests #########

if [[ -n "${GO}" || -n "${ASSIGN}" ]]; then

    log "Ignoring additional browser URL request."
    exit 0

fi

######### Check startup settings #########

if [[ -n "${DISABLE_CUSTOM_STARTUP:-}" && \
      -z "${FORCE:-}" ]]; then

    log "Custom startup is disabled."
    exit 0

fi

######### Prevent duplicate provisioning #########

mkdir -p "${SESSION_DIR}"
chmod 700 "${SESSION_DIR}"

exec 9>"${SESSION_DIR}/startup.lock"

if ! flock -n 9; then

    log "Jupyter workspace supervisor is already running."
    exit 0

fi

trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

######### Wait for Kasm desktop #########

/usr/bin/filter_ready
/usr/bin/desktop_ready

######### Initialize GPU workspace #########

rm -f "${URL_FILE}"

log "Starting GPU workspace provisioning..."

/usr/local/bin/gpu-jupyter.sh \
    9>&- \
    > "${PROVISION_LOG}" 2>&1 &

PROVISION_PID=$!

######### Wait for authenticated URL #########

while [[ ! -s "${URL_FILE}" ]]; do

    if ! kill -0 "${PROVISION_PID}" 2>/dev/null; then

        log "ERROR: GPU provisioning failed."
        log "Check ${PROVISION_LOG}"

        exit 1

    fi

    sleep 2

done

IFS= read -r URL < "${URL_FILE}"

######### Validate launch URL #########

if [[ ! "${URL}" =~ ^http://127\.0\.0\.1:8888/lab\?token=[a-f0-9]{64}$ ]]; then

    log "ERROR: Invalid Jupyter launch URL."
    exit 1

fi

######### Browser arguments #########

ARGS=("${DEFAULT_ARGS[@]}")

if [[ -n "${APP_ARGS:-}" ]]; then

    read -r -a ARGS <<< "${APP_ARGS}"

fi

######### Chrome supervisor #########

log "Jupyter GPU workspace is ready."
log "Starting authenticated JupyterLab."

while true; do

    if ! kill -0 "${PROVISION_PID}" 2>/dev/null; then

        log "ERROR: Jupyter GPU backend disconnected."
        exit 1

    fi

    if ! pgrep -u "$(id -u)" -x "${PGREP}" \
        >/dev/null 2>&1; then

        log "Launching JupyterLab..."

        "${START_COMMAND}" \
            "${ARGS[@]}" \
            --app="${URL}" \
            9>&- &

        BROWSER_PID=$!

        while kill -0 "${BROWSER_PID}" 2>/dev/null; do

            if ! kill -0 "${PROVISION_PID}" 2>/dev/null; then

                log "ERROR: GPU backend disconnected."
                exit 1

            fi

            sleep 2

        done

        wait "${BROWSER_PID}" || true

        BROWSER_PID=""

        log "Chrome exited."
        log "Browser will be restarted."

    fi

    sleep 1

done
