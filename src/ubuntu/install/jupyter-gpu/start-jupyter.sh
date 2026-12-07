#!/usr/bin/env bash

set -Eeuo pipefail

export HOME=/home/gpuuser

if [[ -z "${JUPYTER_TOKEN:-}" ]]; then
    echo "ERROR: JUPYTER_TOKEN is not configured."
    exit 1
fi

echo "========================================"
echo "Skylus Jupyter GPU Workspace"
echo "========================================"

echo "Python version:"
python3 --version

echo "GPU information:"
nvidia-smi || true

echo "HAMi allocation:"

env | grep -E \
    '^(CUDA_DEVICE_MEMORY_LIMIT|CUDA_DEVICE_SM_LIMIT|NVIDIA_VISIBLE_DEVICES|HAMI_)' \
    || true

echo "Starting JupyterLab..."

exec jupyter lab \
    --ServerApp.ip=0.0.0.0 \
    --ServerApp.port=8888 \
    --ServerApp.port_retries=0 \
    --ServerApp.open_browser=False \
    --ServerApp.root_dir=/workspace \
    --ServerApp.allow_remote_access=True \
    --ServerApp.log_level=INFO
