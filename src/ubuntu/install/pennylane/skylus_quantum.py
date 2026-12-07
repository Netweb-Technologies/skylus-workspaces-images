import os
import ctypes
import pennylane as qml


def cuda_device_count():
    if os.environ.get("CUDA_VISIBLE_DEVICES") == "-1":
        return 0

    try:
        cuda = ctypes.CDLL("libcuda.so.1")

        if cuda.cuInit(0) != 0:
            return 0

        count = ctypes.c_int()

        if cuda.cuDeviceGetCount(ctypes.byref(count)) != 0:
            return 0

        return count.value

    except OSError:
        return 0


def quantum_device(wires, backend="auto"):
    if backend == "auto":
        backend = "gpu" if cuda_device_count() else "cpu"

    if backend == "gpu":
        return qml.device("lightning.gpu", wires=wires)

    if backend == "cpu":
        return qml.device("lightning.qubit", wires=wires)

    raise ValueError("Backend must be auto, cpu or gpu")
