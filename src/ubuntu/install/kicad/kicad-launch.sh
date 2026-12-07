#!/usr/bin/env bash

set -Eeuo pipefail

# Preserve the native Kasm session account and HOME.
# KiCad projects are written to the user's own storage.

mkdir -p "$HOME/KiCad-Projects"

cd "$HOME/KiCad-Projects"

# Use VirtualGL only when the native workspace runtime
# has provided the necessary graphics devices.

VGL="/opt/VirtualGL/bin/vglrun"

if [[ -x "$VGL" ]] &&
   [[ -n "${KASM_EGL_CARD:-}" ]] &&
   [[ -n "${KASM_RENDERD:-}" ]] &&
   [[ -O "$KASM_RENDERD" ]] &&
   [[ -O "$KASM_EGL_CARD" ]]; then

    echo "[KICAD] Starting with VirtualGL acceleration"

    exec "$VGL" \
        -d "$KASM_EGL_CARD" \
        /usr/bin/kicad "$@"

else

    echo "[KICAD] Starting with native display rendering"

    exec /usr/bin/kicad "$@"

fi
