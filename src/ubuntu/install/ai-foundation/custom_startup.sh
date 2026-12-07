#!/usr/bin/env bash

set -u

if [[ -n "${DISABLE_CUSTOM_STARTUP:-}" && -z "${FORCE:-}" ]]; then
    exit 0
fi

for arg in "$@"; do
    case "$arg" in
        -g|--go|-a|--assign)
            exit 0
            ;;
    esac
done



STATE="$HOME/.local/state/skylus-ai-foundation"

mkdir -p "$STATE"
chmod 700 "$STATE"

(
    echo "[AI-FOUNDATION] Waiting for desktop"

    /usr/bin/desktop_ready || exit 1

    echo "[AI-FOUNDATION] Desktop ready"

    /usr/local/bin/start-ai-foundation

) >> "$STATE/startup.log" 2>&1 &

exit 0

