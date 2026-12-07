#!/usr/bin/env bash
set -Eeuo pipefail

python -m pip install \
    torch==2.6.0 \
    torchvision==0.21.0 \
    --index-url https://download.pytorch.org/whl/cu124

python -m pip install \
    opencv-python-headless==4.11.0.86 \
    tensorboard==2.19.0 \
    einops==0.8.1

python -c \
    "import torch, torchvision, cv2; print(torch.__version__)"
