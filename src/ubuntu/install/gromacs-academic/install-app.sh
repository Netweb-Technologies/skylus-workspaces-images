#!/usr/bin/env bash
set -Eeuo pipefail

APP="$1"

apt-get install -y --no-install-recommends \
    cmake libfftw3-dev libhwloc-dev \
    libgomp1 libxml2-dev gnuplot-nox

bash /dockerstartup/install/skylus-academic-common/install-cuda.sh

export CUDA_HOME=/usr/local/cuda-12.8
export PATH="$CUDA_HOME/bin:$PATH"
export CUDACXX="$CUDA_HOME/bin/nvcc"
export CUDAHOSTCXX=/usr/bin/g++-13
export LD_LIBRARY_PATH="$CUDA_HOME/lib64:${LD_LIBRARY_PATH:-}"

VERSION="2025.4"

TMP="$(mktemp -d)"

curl -fsSL --retry 3 \
    "https://ftp.gromacs.org/gromacs/gromacs-$VERSION.tar.gz" \
    -o "$TMP/gromacs.tar.gz"

tar -xzf "$TMP/gromacs.tar.gz" -C "$TMP"

cmake \
    -S "$TMP/gromacs-$VERSION" \
    -B "$TMP/build" \
    -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_INSTALL_PREFIX=/usr/local/gromacs \
    -DGMX_GPU=CUDA \
    -DCMAKE_CUDA_COMPILER=/usr/local/cuda-12.8/bin/nvcc \
    -DCMAKE_CUDA_HOST_COMPILER=/usr/bin/g++-13 \
    -DCMAKE_CUDA_ARCHITECTURES=80 \
    -DGMX_CUDA_TARGET_SM=80 \
    -DCUDAToolkit_ROOT=/usr/local/cuda-12.8 \
    -DGMX_BUILD_OWN_FFTW=OFF \
    -DGMX_FFT_LIBRARY=fftw3 \
    -DGMX_MPI=OFF \
    -DGMX_OPENMP=ON \
    -DGMX_SIMD=AVX2_256 \
    -DBUILD_TESTING=OFF \
    -DGMX_BUILD_UNITTESTS=OFF

cmake --build "$TMP/build" --parallel 8
cmake --install "$TMP/build"

rm -rf "$TMP"

echo '/usr/local/gromacs/lib' \
    > /etc/ld.so.conf.d/skylus-gromacs.conf

ldconfig

/usr/local/gromacs/bin/gmx --version

python -m pip install \
    MDAnalysis==2.9.0 \
    biopython==1.85
