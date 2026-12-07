#!/usr/bin/env bash
set -Eeuo pipefail

export PATH="/opt/skylus/openfoam/venv/bin:/usr/local/gromacs/bin:/usr/local/cuda-12.8/bin:$PATH"

MODE="${1:-cpu}"

python -m pip check
python --version
jupyter lab --version

echo "========== openfoam VALIDATION =========="
openfoam-command blockMesh -help
openfoam-command checkMesh -help
pvpython -c "from paraview.simple import Sphere; s=Sphere(); s.UpdatePipeline(); print('ParaView pipeline: PASS')"
echo "APPLICATION VALIDATION: PASS"
