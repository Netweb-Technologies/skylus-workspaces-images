#!/usr/bin/env bash

set -Eeuo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

APP="/opt/skylus/cirq"
VENV="$APP/venv"
PROFILE="/home/kasm-default-profile"

export DEBIAN_FRONTEND=noninteractive
export PIP_NO_CACHE_DIR=1

echo "[CIRQ] Installing system utilities"

apt-get update

apt-get install -y --no-install-recommends \
    ca-certificates \
    curl \
    wget \
    bzip2 \
    tar \
    git \
    build-essential \
    openssl \
    procps \
    util-linux \
    libgomp1 \
    xdg-utils \
    fonts-dejavu-core

mkdir -p \
    "$APP/notebooks" \
    "$APP/docs" \
    "$PROFILE/Desktop" \
    /usr/local/share/applications

echo "[CIRQ] Installing isolated environment manager"

TMP="$(mktemp -d)"

curl -fsSL --retry 3 \
    https://micro.mamba.pm/api/micromamba/linux-64/2.3.2 \
    -o "$TMP/micromamba.tar.bz2"

tar -xjf "$TMP/micromamba.tar.bz2" \
    -C "$TMP" bin/micromamba

install -m 755 \
    "$TMP/bin/micromamba" \
    /usr/local/bin/micromamba

rm -rf "$TMP"

export MAMBA_ROOT_PREFIX=/opt/skylus/mamba

# Resolve CUDA packages at build time, when
# the container does not have GPU passthrough.
export CONDA_OVERRIDE_CUDA=12.9

echo "[CIRQ] Installing CUDA-enabled qsim environment"

micromamba create -y \
    --prefix "$VENV" \
    --override-channels \
    --channel conda-forge \
    --strict-channel-priority \
    --file "$HERE/environment.txt"

unset CONDA_OVERRIDE_CUDA

export PATH="$VENV/bin:$PATH"

echo "[CIRQ] Verifying installed GPU package"

micromamba list --prefix "$VENV" |
    grep -E 'qsimcirq|cuda-version|custatevec|cuquantum'

SITE="$("$VENV/bin/python" -c \
    'import site; print(site.getsitepackages()[0])')"

install -m 644 \
    "$HERE/skylus_quantum.py" \
    "$SITE/skylus_quantum.py"

echo "[CIRQ] Registering Jupyter kernel"

"$VENV/bin/python" -m ipykernel install \
    --prefix="$VENV" \
    --name=skylus-cirq \
    --display-name="Python - Cirq"

echo "[CIRQ] Installing customer resources"

cp -a "$HERE/notebooks/." "$APP/notebooks/"

install -m 644 \
    "$HERE/resources/GETTING_STARTED.md" \
    "$APP/docs/GETTING_STARTED.md"

install -m 755 \
    "$HERE/start-cirq.sh" \
    /usr/local/bin/start-cirq

install -m 755 \
    "$HERE/validate.sh" \
    /usr/local/bin/cirq-validate

install -m 644 \
    "$HERE/cirq.svg" \
    /usr/share/pixmaps/skylus-cirq.svg

install -m 755 \
    "$HERE/cirq.desktop" \
    "$PROFILE/Desktop/cirq.desktop"

install -m 644 \
    "$HERE/cirq.desktop" \
    /usr/local/share/applications/cirq.desktop

echo "[CIRQ] CPU validation"

/usr/local/bin/cirq-validate cpu

echo "[CIRQ] Recording resolved environment"

micromamba list \
    --prefix "$VENV" \
    --explicit \
    > "$APP/environment-resolved.txt"

"$VENV/bin/python" -m pip freeze \
    > "$APP/requirements-resolved.txt"

echo "[CIRQ] Cleaning package caches"

micromamba clean --all --yes

apt-get clean

rm -rf \
    /var/lib/apt/lists/* \
    /root/.cache/pip

echo "[CIRQ] Installation completed"
