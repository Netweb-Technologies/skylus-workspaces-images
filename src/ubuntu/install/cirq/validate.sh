#!/usr/bin/env bash

set -Eeuo pipefail

export PATH="/opt/skylus/cirq/venv/bin:$PATH"
export PIP_NO_CACHE_DIR=1

MODE="${1:-cpu}"

python - "$MODE" <<'PY'
import sys
import importlib.metadata as md

import cirq
import numpy as np

from skylus_quantum import (
    quantum_simulator,
    cuda_device_count
)

mode = sys.argv[1]

print("=" * 48)
print("Skylus Workspaces - Cirq Validation")
print("=" * 48)

for package in [
    "cirq-core",
    "qsimcirq",
    "jupyterlab",
    "numpy",
    "scipy",
    "matplotlib",
    "pandas"
]:
    print(f"{package:24}: {md.version(package)}")

print("CUDA devices:", cuda_device_count())
print("Requested backend:", mode)

if mode == "gpu":
    assert cuda_device_count() > 0

q = cirq.LineQubit.range(2)

circuit = cirq.Circuit(
    cirq.H(q[0]),
    cirq.CNOT(q[0], q[1])
)

simulator = quantum_simulator(mode)

result = simulator.simulate(circuit)

state = result.final_state_vector

expected = np.array([
    1 / np.sqrt(2),
    0,
    0,
    1 / np.sqrt(2)
])

assert np.allclose(
    state, expected, atol=1e-6
)

print("Bell state:", state)

measured = circuit.copy()

measured.append(
    cirq.measure(*q, key="result")
)

samples = simulator.run(
    measured, repetitions=2048
)

counts = samples.histogram(key="result")

print("Measurement counts:", dict(counts))

assert set(counts).issubset({0, 3})
assert sum(counts.values()) == 2048

print("Statevector simulation: PASS")
print("Measurement simulation: PASS")

# Verify a larger, nontrivial circuit against
# Cirq's independent CPU reference simulator.

q = cirq.LineQubit.range(12)

circuit = cirq.Circuit()

for layer in range(4):

    circuit.append(
        cirq.ry(0.31 + layer * 0.1)(x)
        for x in q
    )

    circuit.append(
        cirq.CNOT(q[i], q[i + 1])
        for i in range(len(q) - 1)
    )

actual = simulator.simulate(
    circuit
).final_state_vector

reference = cirq.Simulator().simulate(
    circuit
).final_state_vector

assert np.allclose(
    actual, reference, atol=1e-5
)

print("12-qubit reference comparison: PASS")
print(f"{mode.upper()} SIMULATION: PASS")
PY

python -m pip check

echo "CIRQ VALIDATION: PASS"
