#!/usr/bin/env bash

set -Eeuo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

APP="/opt/skylus/pennylane"
VENV="$APP/venv"
PROFILE="/home/kasm-default-profile"

export DEBIAN_FRONTEND=noninteractive
export PIP_NO_CACHE_DIR=1

echo "[PENNYLANE] Installing system dependencies"

apt-get update

apt-get install -y --no-install-recommends \
    python3 \
    python3-venv \
    python3-dev \
    build-essential \
    git \
    curl \
    wget \
    jq \
    openssl \
    procps \
    util-linux \
    ca-certificates \
    libgomp1 \
    xdg-utils \
    fonts-dejavu-core

mkdir -p \
    "$APP/notebooks" \
    "$APP/docs" \
    "$PROFILE/Desktop" \
    /usr/local/share/applications

echo "[PENNYLANE] Creating virtual environment"

python3 -m venv "$VENV"

"$VENV/bin/python" -m pip install \
    pip==25.2 \
    setuptools==80.9.0 \
    wheel==0.45.1

echo "[PENNYLANE] Installing PyTorch CUDA 12.4"

"$VENV/bin/python" -m pip install \
    torch==2.6.0 \
    --index-url https://download.pytorch.org/whl/cu124

echo "[PENNYLANE] Installing quantum frameworks"

"$VENV/bin/python" -m pip install \
    -r "$HERE/requirements.txt"

SITE="$("$VENV/bin/python" -c \
    'import site; print(site.getsitepackages()[0])')"

install -m 644 \
    "$HERE/skylus_quantum.py" \
    "$SITE/skylus_quantum.py"

echo "[PENNYLANE] Configuring CUDA libraries"

find "$SITE/nvidia" "$SITE/cuquantum" \
    -type d -name lib \
    2>/dev/null |
    sort -u \
    > /etc/ld.so.conf.d/skylus-pennylane.conf || true

ldconfig

echo "[PENNYLANE] Registering Jupyter kernel"

"$VENV/bin/python" -m ipykernel install \
    --prefix="$VENV" \
    --name=skylus-pennylane \
    --display-name="Python - PennyLane"

echo "[PENNYLANE] Installing laboratory material"

cp -a "$HERE/notebooks/." "$APP/notebooks/"

install -m 644 \
    "$HERE/resources/GETTING_STARTED.md" \
    "$APP/docs/GETTING_STARTED.md"

install -m 755 \
    "$HERE/start-pennylane.sh" \
    /usr/local/bin/start-pennylane

install -m 755 \
    "$HERE/validate.sh" \
    /usr/local/bin/pennylane-validate

install -m 644 \
    "$HERE/pennylane.svg" \
    /usr/share/pixmaps/skylus-pennylane.svg

install -m 755 \
    "$HERE/pennylane.desktop" \
    "$PROFILE/Desktop/pennylane.desktop"

install -m 644 \
    "$HERE/pennylane.desktop" \
    /usr/local/share/applications/pennylane.desktop

echo "[PENNYLANE] CPU validation"

/usr/local/bin/pennylane-validate cpu

echo "[PENNYLANE] Recording resolved dependencies"

"$VENV/bin/python" -m pip freeze \
    > "$APP/requirements-resolved.txt"

echo "[PENNYLANE] Cleaning installation artifacts"

apt-get clean

rm -rf \
    /var/lib/apt/lists/* \
    /root/.cache/pip

find "$APP" -type f -name '*.pyc' -delete

echo "[PENNYLANE] Installation completed"
