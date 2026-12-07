#!/usr/bin/env bash

set -Eeuo pipefail

export DEBIAN_FRONTEND=noninteractive

PROFILE="/home/kasm-default-profile"
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

echo "[KICAD] Installing repository utilities"

apt-get update

apt-get install -y --no-install-recommends \
    software-properties-common \
    ca-certificates \
    curl \
    wget \
    nano \
    gnupg \
    fonts-dejavu-core \
    libgl1-mesa-dri \
    libglu1-mesa \
    libegl1 \
    mesa-utils \
    libxi6 \
    libxrender1 \
    libxrandr2 \
    xdg-utils \
    wmctrl \
    procps \
    util-linux \
    xvfb \
    xauth

echo "[KICAD] Adding official stable repository"

add-apt-repository -y -n \
    ppa:kicad/kicad-10.0-releases

apt-get update

echo "[KICAD] Available version"

apt-cache policy kicad

CANDIDATE="$(
    apt-cache policy kicad |
    awk '/Candidate:/ {print $2; exit}'
)"

if [[ ! "$CANDIDATE" =~ ^([0-9]+:)?10\. ]]; then
    echo "ERROR: KiCad 10 stable package unavailable"
    echo "Candidate: $CANDIDATE"
    exit 1
fi

echo "[KICAD] Installing application and offline libraries"

apt-get install -y --install-recommends \
    "kicad=$CANDIDATE" \
    kicad-symbols \
    kicad-footprints \
    kicad-packages3d \
    kicad-templates

echo "[KICAD] Installing application launcher"

install -m 755 \
    "$HERE/kicad-launch.sh" \
    /usr/local/bin/kicad-launch

install -m 755 \
    "$HERE/validate.sh" \
    /usr/local/bin/kicad-validate

echo "[KICAD] Configuring desktop integration"

mkdir -p \
    "$PROFILE/Desktop" \
    /usr/local/share/applications \
    /opt/skylus/kicad/docs

cat > /usr/local/share/applications/skylus-kicad.desktop <<'DESKTOP'
[Desktop Entry]
Version=1.0
Type=Application
Name=KiCad
GenericName=Electronic Design Automation
Comment=Skylus Workspaces - Electronic Design Laboratory
Exec=/usr/local/bin/kicad-launch %F
Icon=kicad
Terminal=false
Categories=Development;Electronics;Engineering;
StartupNotify=true
DESKTOP

install -m 755 \
    /usr/local/share/applications/skylus-kicad.desktop \
    "$PROFILE/Desktop/kicad.desktop"

echo "[KICAD] Recording installed versions"

kicad-cli version \
    | tee /opt/skylus/kicad/version.txt

dpkg-query -W 'kicad*' \
    > /opt/skylus/kicad/packages-resolved.txt

echo "[KICAD] Verifying installed libraries"

/usr/local/bin/kicad-validate

chown -R 1000:0 "$PROFILE"

echo "[KICAD] Cleaning installation cache"

apt-get clean

rm -rf /var/lib/apt/lists/*

echo "KICAD INSTALLATION: PASS"

