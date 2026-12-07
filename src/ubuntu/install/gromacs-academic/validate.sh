#!/usr/bin/env bash
set -Eeuo pipefail

export PATH="/opt/skylus/gromacs-academic/venv/bin:/usr/local/gromacs/bin:/usr/local/cuda-12.8/bin:$PATH"

MODE="${1:-cpu}"

python -m pip check
python --version
jupyter lab --version

echo "========== gromacs-academic VALIDATION =========="
gmx --version
gmx --version 2>&1 | grep -Ei 'GPU support.*CUDA'

python -c "import MDAnalysis; import Bio"

if [[ "$MODE" == gpu ]]; then
    nvidia-smi
fi
echo "APPLICATION VALIDATION: PASS"
