#!/usr/bin/env bash

set -Eeuo pipefail

export PATH="/opt/skylus/pennylane/venv/bin:$PATH"
export PIP_NO_CACHE_DIR=1

MODE="${1:-cpu}"

python - "$MODE" <<'PY'
import sys
import importlib.metadata as md
import numpy as np
import pennylane as qml
import torch

from skylus_quantum import (
    quantum_device,
    cuda_device_count
)

mode = sys.argv[1]

print("=" * 48)
print("Skylus Workspaces - PennyLane Validation")
print("=" * 48)

for package in [
    "pennylane",
    "pennylane-lightning",
    "pennylane-lightning-gpu",
    "torch",
    "jupyterlab",
    "numpy",
    "scipy"
]:
    print(f"{package:28}: {md.version(package)}")

print("CUDA devices:", cuda_device_count())
print("PyTorch CUDA:", torch.cuda.is_available())

dev = quantum_device(2, mode)

@qml.qnode(dev)
def bell():
    qml.Hadamard(wires=0)
    qml.CNOT(wires=[0, 1])
    return qml.probs(wires=[0, 1])

result = bell()

print("Backend:", dev.name)
print("Bell probabilities:", result)

assert np.allclose(
    result, [0.5, 0, 0, 0.5],
    atol=1e-6
)

@qml.qnode(dev, interface="torch", diff_method="adjoint")
def differentiable_circuit(theta):
    qml.RY(theta, wires=0)
    return qml.expval(qml.PauliZ(0))

theta = torch.tensor(
    0.5, dtype=torch.float64,
    requires_grad=True
)

value = differentiable_circuit(theta)
value.backward()

print("Gradient:", theta.grad.item())

assert abs(
    theta.grad.item() + np.sin(0.5)
) < 1e-6

if mode == "gpu":
    assert cuda_device_count() > 0
    assert "gpu" in dev.name.lower()
    assert torch.cuda.is_available()

    x = torch.ones(1024, device="cuda")
    assert x.sum().item() == 1024

    print("CUDA tensor test: PASS")

print(f"{mode.upper()} SIMULATION: PASS")
print("QUANTUM DIFFERENTIATION: PASS")
PY

python -m pip check

echo "PENNYLANE VALIDATION: PASS"
