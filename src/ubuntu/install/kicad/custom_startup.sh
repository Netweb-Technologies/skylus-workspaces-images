#!/usr/bin/env bash

set -eo pipefail

START_COMMAND="/usr/local/bin/kicad-launch"
PGREP="kicad"

export MAXIMIZE="true"
export MAXIMIZE_NAME="KiCad"

MAXIMIZE_SCRIPT="${STARTUPDIR:-/dockerstartup}/maximize_window.sh"

GO=""
ASSIGN=""
OPT_URL=""
FORCE=""
URL=""

OPTIONS=$(getopt \
    -o gau: \
    -l go,assign,url: \
    -n "$0" -- "$@") || exit 1

eval set -- "$OPTIONS"

while [[ "$1" != -- ]]; do

    case "$1" in

        -g|--go)
            GO=true
            shift
            ;;

        -a|--assign)
            ASSIGN=true
            shift
            ;;

        -u|--url)
            OPT_URL="$2"
            shift 2
            ;;

        *)
            echo "Unknown option: $1" >&2
            exit 1
            ;;
    esac

done

shift

FORCE="${2:-}"

# Optional application arguments.
# Avoid evaluating APP_ARGS as executable shell code.

ARGS=()

if [[ -n "${APP_ARGS:-}" ]]; then
    read -r -a ARGS <<< "$APP_ARGS"
fi

wait_for_desktop() {

    if [[ -x /usr/bin/filter_ready ]]; then
        /usr/bin/filter_ready
    fi

    if [[ -x /usr/bin/desktop_ready ]]; then
        /usr/bin/desktop_ready
    fi
}

maximize_application() {

    # Use the inherited single-application maximizer.
    # Keep KiCad dialogs and child editor windows functional.

    if [[ -f "$MAXIMIZE_SCRIPT" ]]; then
        bash "$MAXIMIZE_SCRIPT" &
    fi
}

launch_application() {

    local -a launch_args=("${ARGS[@]}")

    # KiCad opens local project files rather than
    # arbitrary browser URLs.

    if [[ -n "${URL:-}" && -f "$URL" ]]; then
        launch_args+=("$URL")
    fi

    "$START_COMMAND" "${launch_args[@]}"
}

kasm_exec() {

    URL="${OPT_URL:-${1:-}}"

    if [[ -z "$URL" ]]; then
        echo "[KICAD] No project specified. Nothing to open."
        return 0
    fi

    if [[ ! -f "$URL" ]]; then
        echo "[KICAD] Not an accessible local project: $URL"
        return 1
    fi

    case "$URL" in

        *.kicad_pro)
            wait_for_desktop
            "$START_COMMAND" "$URL"
            ;;

        *.kicad_pcb)
            wait_for_desktop
            /usr/bin/pcbnew "$URL"
            ;;

        *.kicad_sch)
            wait_for_desktop
            /usr/bin/eeschema "$URL"
            ;;

        *)
            echo "[KICAD] Unsupported project file"
            return 1
            ;;
    esac
}

kasm_startup() {

    URL="${KASM_URL:-${LAUNCH_URL:-}}"

    if [[ -n "${DISABLE_CUSTOM_STARTUP:-}" &&
          -z "$FORCE" ]]; then

        echo "[KICAD] Custom startup disabled"
        return 0
    fi

    wait_for_desktop

    echo "[KICAD] Entering single-application startup loop"

    while true; do

        if ! pgrep -u "$(id -u)" -x "$PGREP" >/dev/null; then

            maximize_application

            if launch_application; then
                echo "[KICAD] Application closed"
            else
                echo "[KICAD] Application exited with an error"
            fi

        fi

        sleep 3

    done
}

if [[ -n "$GO" || -n "$ASSIGN" ]]; then
    kasm_exec "${1:-}"
else
    kasm_startup
fi

