#!/usr/bin/env bash
set -Eeuo pipefail

PYTHON="/opt/skylus/qiskit/venv/bin/python"

echo "========================================"
echo " Skylus Workspaces - Qiskit Validation"
echo "========================================"

"$PYTHON" <<'PY'
from importlib.metadata import version

packages = [
    "qiskit",
    "qiskit-aer-gpu",
    "qiskit-algorithms",
    "qiskit-optimization",
    "qiskit-nature",
    "jupyterlab",
    "numpy",
    "scipy",
    "matplotlib",
]

for package in packages:
    print(f"{package:24s}: {version(package)}")

import qiskit_algorithms
import qiskit_optimization
import qiskit_nature

from qiskit import QuantumCircuit, transpile
from qiskit_aer import AerSimulator

circuit = QuantumCircuit(2, 2)
circuit.h(0)
circuit.cx(0, 1)
circuit.measure([0, 1], [0, 1])

simulator = AerSimulator(device="CPU")
compiled = transpile(circuit, simulator)

result = simulator.run(
    compiled,
    shots=1024,
    seed_simulator=42
).result()

counts = result.get_counts()

print("\nBell state simulation:", counts)

assert set(counts).issubset({"00", "11"})
assert sum(counts.values()) == 1024

print("\nAvailable simulator devices:")
print(simulator.available_devices())

print("\nCPU quantum simulation: PASS")
print("Quantum framework imports: PASS")
PY

"$PYTHON" -m pip check

echo
echo "========== NVIDIA GPU =========="

if command -v nvidia-smi >/dev/null 2>&1; then
    nvidia-smi -L || true
else
    echo "NVIDIA GPU not exposed to this workspace."
fi

echo
echo "QISKIT VALIDATION: PASS"
