#!/usr/bin/env bash
set -Eeuo pipefail

apt-get install -y --no-install-recommends \
    gcc g++ gfortran \
    openmpi-bin libopenmpi-dev \
    libopenblas-dev liblapack-dev \
    libfftw3-dev \
    cmake ninja-build \
    gdb valgrind \
    numactl hwloc \
    htop time \
    blender paraview python3-paraview \
    gnuplot-nox

bash /dockerstartup/install/skylus-academic-common/install-cuda.sh

python -m pip install mpi4py==4.0.3

gcc --version
gfortran --version
mpicc --version
/usr/local/cuda-12.8/bin/nvcc --version
