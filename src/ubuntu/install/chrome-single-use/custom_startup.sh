#!/usr/bin/env bash

set -e

START_COMMAND="google-chrome"
PGREP="chrome"
MAXIMIZE="true"

URL_FILE="/dockerstartup/config/launch-url"

DEFAULT_ARGS=""

if [[ "${MAXIMIZE}" == "true" ]]; then
    DEFAULT_ARGS+=" --start-maximized"
fi

DEFAULT_ARGS+=" --no-first-run"
DEFAULT_ARGS+=" --no-default-browser-check"
DEFAULT_ARGS+=" --disable-session-crashed-bubble"
DEFAULT_ARGS+=" --disable-infobars"
DEFAULT_ARGS+=" --disable-pinch"
DEFAULT_ARGS+=" --disable-sync"
DEFAULT_ARGS+=" --disable-translate"
DEFAULT_ARGS+=" --overscroll-history-navigation=0"

#
# APP_ARGS can override the standard browser arguments if intentionally
# configured in Kasm.
#
ARGS="${APP_ARGS:-${DEFAULT_ARGS}}"


log()
{
    echo "[single-app-chrome] $*"
}


trim()
{
    local value="$1"

    value="${value#"${value%%[![:space:]]*}"}"
    value="${value%"${value##*[![:space:]]}"}"

    printf '%s' "${value}"
}


validate_url()
{
    local url="$1"

    #
    # Only permit normal web URLs.
    #
    # Blocks:
    #
    # file://
    # chrome://
    # javascript:
    # data:
    #
    case "${url}" in
        http://*|https://*)
            ;;
        *)
            return 1
            ;;
    esac

    #
    # Reject whitespace/control-character injection.
    #
    if printf '%s' "${url}" | LC_ALL=C grep -q '[[:cntrl:][:space:]]'; then
        return 1
    fi

    return 0
}


get_launch_url()
{
    local url=""

    #
    # Priority 1:
    # Workspace File Mapping
    #
    # This is the preferred Skylus Workspace configuration method.
    #
    if [[ -r "${URL_FILE}" ]]; then

        IFS= read -r url < "${URL_FILE}" || true

    #
    # Priority 2:
    # Explicit Kasm URL
    #
    elif [[ -n "${KASM_URL:-}" ]]; then

        url="${KASM_URL}"

    #
    # Priority 3:
    # LAUNCH_URL environment variable
    #
    elif [[ -n "${LAUNCH_URL:-}" ]]; then

        url="${LAUNCH_URL}"

    fi

    url="$(trim "${url}")"

    if [[ -z "${url}" ]]; then

        log "ERROR: No launch URL configured."
        log "Expected File Mapping:"
        log "${URL_FILE}"

        return 1
    fi

    if ! validate_url "${url}"; then

        log "ERROR: Invalid launch URL."
        log "Only http:// and https:// URLs are permitted."

        return 1
    fi

    printf '%s' "${url}"
}


launch_chrome()
{
    local url="$1"

    log "Launching Chrome in single-application mode."
    log "URL: ${url}"

    /usr/bin/filter_ready
    /usr/bin/desktop_ready

    set +e

    ${START_COMMAND} \
        ${ARGS} \
        --app="${url}"

    local rc=$?

    set -e

    return "${rc}"
}


#
# Maintain compatibility with the standard Kasm Chrome
# custom_startup.sh interface.
#
options=$(getopt -o gau: -l go,assign,url: -n "$0" -- "$@") || exit 1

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
            echo "Bad option: $1" >&2
            exit 1
            ;;

    esac

done

shift


kasm_exec()
{
    #
    # Standard Kasm Chrome images use --go/--assign/--url
    # to open URLs inside an already-running browser.
    #
    # This image intentionally blocks that behavior while
    # Chrome is running so that an additional browser tab/window
    # cannot be created through the Kasm exec mechanism.
    #

    if pgrep -x "${PGREP}" >/dev/null 2>&1; then

        log "Chrome is already running."
        log "Ignoring additional URL request to preserve single-app mode."

        return 0
    fi

    local url=""

    if [[ -n "${OPT_URL}" ]]; then
        url="${OPT_URL}"
    fi

    url="$(trim "${url}")"

    if [[ -z "${url}" ]]; then

        log "No URL specified for exec request. Ignoring."

        return 0
    fi

    if ! validate_url "${url}"; then

        log "Rejected invalid exec URL."

        return 1
    fi

    launch_chrome "${url}" || true
}


kasm_startup()
{
    local url

    if ! url="$(get_launch_url)"; then

        log "Chrome startup aborted."
        log "Configure the Workspace File Mapping:"
        log "${URL_FILE}"

        return 1
    fi

    if [[ -z "${DISABLE_CUSTOM_STARTUP:-}" || -n "${FORCE:-}" ]]; then

        log "Entering single-app browser supervisor."

        while true; do

            if ! pgrep -x "${PGREP}" >/dev/null 2>&1; then

                log "Chrome is not running."

                #
                # Do NOT allow a Chrome crash/non-zero exit code
                # to terminate our supervisor.
                #
                launch_chrome "${url}" || true

                log "Chrome exited."
                log "Browser will be restarted."

            fi

            sleep 1

        done

    fi
}


if [[ -n "${GO}" || -n "${ASSIGN}" ]]; then

    kasm_exec

else

    kasm_startup

fi