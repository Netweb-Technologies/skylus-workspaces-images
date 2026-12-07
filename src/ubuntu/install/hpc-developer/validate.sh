#!/usr/bin/env bash
set -Eeuo pipefail

export PATH="/opt/skylus/hpc-developer/venv/bin:/usr/local/gromacs/bin:/usr/local/cuda-12.8/bin:$PATH"

MODE="${1:-cpu}"

python -m pip check
python --version
jupyter lab --version

echo "========== hpc-developer VALIDATION =========="
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

SRC="/opt/skylus/hpc-developer/examples"

gcc -fopenmp "$SRC/openmp_pi.c" -o "$TMP/pi"
"$TMP/pi"

mpicc "$SRC/mpi_hello.c" -o "$TMP/mpi"
mpirun -np 2 "$TMP/mpi"

nvcc -arch=sm_80 \
    "$SRC/cuda_vector.cu" \
    -o "$TMP/cuda-test"

if [[ "$MODE" == gpu ]]; then
    "$TMP/cuda-test"
fi

python -c "from mpi4py import MPI"
blender --version
pvpython -c "from paraview.simple import Sphere; s=Sphere(); s.UpdatePipeline(); print('ParaView pipeline: PASS')"
echo "APPLICATION VALIDATION: PASS"
