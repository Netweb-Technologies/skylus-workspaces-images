import ctypes
import os
import qsimcirq


def cuda_device_count():

    if os.environ.get("CUDA_VISIBLE_DEVICES") == "-1":
        return 0

    try:
        driver = ctypes.CDLL("libcuda.so.1")

        if driver.cuInit(0) != 0:
            return 0

        count = ctypes.c_int()

        status = driver.cuDeviceGetCount(
            ctypes.byref(count)
        )

        return count.value if status == 0 else 0

    except OSError:
        return 0


def backend_name(backend="auto"):

    if backend == "auto":
        return "gpu" if cuda_device_count() else "cpu"

    if backend not in ("cpu", "gpu"):
        raise ValueError(
            "Backend must be auto, cpu or gpu"
        )

    return backend


def quantum_simulator(backend="auto", seed=42):

    backend = backend_name(backend)

    if backend == "gpu":

        if cuda_device_count() == 0:
            raise RuntimeError(
                "No CUDA device is assigned to this workspace"
            )

        options = qsimcirq.QSimOptions(
            use_gpu=True,
            gpu_mode=1,
            max_fused_gate_size=2
        )

    else:

        threads = min(
            4,
            len(os.sched_getaffinity(0))
        )

        options = qsimcirq.QSimOptions(
            use_gpu=False,
            cpu_threads=threads,
            max_fused_gate_size=2
        )

    return qsimcirq.QSimSimulator(
        qsim_options=options,
        seed=seed
    )
