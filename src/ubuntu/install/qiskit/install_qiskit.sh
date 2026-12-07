#!/usr/bin/env bash
set -Eeuo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
APP_DIR="/opt/skylus/qiskit"
VENV="${APP_DIR}/venv"
PROFILE="/home/kasm-default-profile"

export DEBIAN_FRONTEND=noninteractive

echo "[QISKIT] Installing system packages"

apt-get update

apt-get install -y --no-install-recommends \
    python3 \
    python3-pip \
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
    nano \
    xdg-utils \
    fonts-dejavu-core

mkdir -p "$APP_DIR"

echo "[QISKIT] Creating Python environment"

python3 -m venv "$VENV"

"$VENV/bin/python" -m pip install \
    --no-cache-dir \
    pip==25.2 \
    setuptools==80.9.0 \
    wheel==0.45.1

echo "[QISKIT] Installing quantum frameworks"

"$VENV/bin/python" -m pip install \
    --no-cache-dir \
    -r "$HERE/requirements.txt"

"$VENV/bin/python" -m pip check

echo "[QISKIT] Configuring Jupyter kernel"

"$VENV/bin/python" -m ipykernel install \
    --prefix="$VENV" \
    --name=skylus-qiskit \
    --display-name="Python - Qiskit"

mkdir -p \
    "$APP_DIR/notebooks" \
    "$APP_DIR/docs" \
    "$PROFILE/Desktop" \
    "$PROFILE/.local/share/applications"

cp -a "$HERE/notebooks/." "$APP_DIR/notebooks/"

install -m 755 \
    "$HERE/start-qiskit.sh" \
    /usr/local/bin/start-qiskit

install -m 755 \
    "$HERE/validate.sh" \
    /usr/local/bin/qiskit-validate

install -m 644 \
    "$HERE/resources/qiskit.svg" \
    /usr/share/pixmaps/skylus-qiskit.svg

install -m 755 \
    "$HERE/qiskit.desktop" \
    "$PROFILE/Desktop/qiskit.desktop"

install -m 644 \
    "$HERE/qiskit.desktop" \
    /usr/share/applications/qiskit.desktop


cp "$HERE/resources/GETTING_STARTED.md" \
    "$APP_DIR/docs/"

"$VENV/bin/python" -m pip freeze \
    > "$APP_DIR/requirements-lock.txt"

echo "[QISKIT] Validating installation"

/usr/local/bin/qiskit-validate

chown -R 1000:0 "$PROFILE"

chmod -R a+rX "$APP_DIR"

apt-get clean
rm -rf /var/lib/apt/lists/*

echo "[QISKIT] Installation completed"
