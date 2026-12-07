#!/usr/bin/env bash
set -Eeuo pipefail

APP_ID="$1"
APP_NAME="$2"
HERE="$3"

COMMON="/dockerstartup/install/skylus-academic-common"
APP="/opt/skylus/$APP_ID"
VENV="$APP/venv"
PROFILE="/home/kasm-default-profile"

export PIP_NO_CACHE_DIR=1
export DEBIAN_FRONTEND=noninteractive

apt-get update

apt-get install -y --no-install-recommends \
    python3 python3-venv python3-dev \
    build-essential git curl wget jq \
    openssl procps util-linux ca-certificates \
    libgomp1 xdg-utils fonts-dejavu-core \
    nano cmake pkg-config

mkdir -p \
    "$APP/notebooks" \
    "$APP/docs" \
    "$PROFILE/Desktop" \
    /usr/local/share/applications

python3 -m venv "$VENV"

"$VENV/bin/python" -m pip install \
    pip==25.2 setuptools==80.9.0 wheel==0.45.1

"$VENV/bin/python" -m pip install \
    -r "$COMMON/requirements.txt"

export PATH="$VENV/bin:$PATH"

# Install application-specific software.
bash "$HERE/install-app.sh" "$APP"

python -m pip check

python -m ipykernel install \
    --prefix="$VENV" \
    --name="skylus-$APP_ID" \
    --display-name="Python - $APP_NAME"

cp -a "$HERE/notebooks/." "$APP/notebooks/"

if [[ -d "$HERE/examples" ]]; then
    mkdir -p "$APP/examples"
    cp -a "$HERE/examples/." "$APP/examples/"
fi

install -m 644 \
    "$HERE/resources/GETTING_STARTED.md" \
    "$APP/docs/GETTING_STARTED.md"

install -m 755 \
    "$HERE/start-$APP_ID.sh" \
    "/usr/local/bin/start-$APP_ID"

install -m 755 \
    "$HERE/validate.sh" \
    "/usr/local/bin/$APP_ID-validate"

install -m 644 \
    "$HERE/app.svg" \
    "/usr/share/pixmaps/skylus-$APP_ID.svg"

install -m 755 \
    "$HERE/app.desktop" \
    "$PROFILE/Desktop/$APP_ID.desktop"

install -m 644 \
    "$HERE/app.desktop" \
    "/usr/local/share/applications/$APP_ID.desktop"

python -m pip freeze > "$APP/requirements-resolved.txt"
dpkg-query -W > "$APP/system-packages.txt"

apt-get clean

rm -rf \
    /var/lib/apt/lists/* \
    /root/.cache/pip

echo "[$APP_NAME] Installation complete"
