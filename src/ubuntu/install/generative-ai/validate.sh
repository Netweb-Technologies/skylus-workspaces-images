#!/usr/bin/env bash
set -Eeuo pipefail

export PATH="/opt/skylus/generative-ai/venv/bin:/usr/local/gromacs/bin:/usr/local/cuda-12.8/bin:$PATH"

MODE="${1:-cpu}"

python -m pip check
python --version
jupyter lab --version

echo "========== generative-ai VALIDATION =========="
python - "$MODE" <<'PY'
import torch
import sys

device = sys.argv[1]

if device == "gpu":
    assert torch.cuda.is_available()
    device = "cuda"

a = torch.ones(
    (256,256),
    device=device
)

b = a @ a

assert b[0,0].item() == 256

print("PyTorch device:", device)
print("Tensor computation: PASS")
PY
echo "APPLICATION VALIDATION: PASS"
