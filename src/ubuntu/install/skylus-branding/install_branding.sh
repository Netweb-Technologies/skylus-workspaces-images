#!/usr/bin/env bash

set -Eeuo pipefail

PROFILE="/home/kasm-default-profile"
BRANDING="/etc/profile.d/99-skylus-branding.sh"

mkdir -p "$PROFILE" /etc/profile.d

cat > "$BRANDING" <<'BRANDING_EOF'
# Skylus Workspaces cosmetic terminal branding.
# Does not change the real Linux user or home directory.

if [ -n "${BASH_VERSION:-}" ]; then
    if [[ $- == *i* ]]; then
        if [[ $EUID -eq 0 ]]; then
            PS1='\[\e[1;31m\]root@skylus\[\e[0m\]:\[\e[1;34m\]\w\[\e[0m\]\$ '
        elif [[ $EUID -eq 1000 ]]; then
            PS1='\[\e[1;32m\]skylus-user@skylus\[\e[0m\]:\[\e[1;34m\]\w\[\e[0m\]\$ '
        fi
    fi
fi
BRANDING_EOF

chmod 644 "$BRANDING"

for RC in \
    "$PROFILE/.bashrc" \
    /etc/bash.bashrc \
    /root/.bashrc
do
    touch "$RC"

    if ! grep -qF '/etc/profile.d/99-skylus-branding.sh' "$RC"; then

        cat >> "$RC" <<'RC_EOF'

# Skylus Workspaces cosmetic branding
if [ -r /etc/profile.d/99-skylus-branding.sh ]; then
    . /etc/profile.d/99-skylus-branding.sh
fi
RC_EOF

    fi
done

chown 1000:0 "$PROFILE/.bashrc"

chmod 644 "$PROFILE/.bashrc"

echo "[SKYLUS] Terminal branding installed successfully"
