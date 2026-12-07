#!/usr/bin/env bash
set -Eeuo pipefail

echo "[OPENFOAM-FIX-V3] Installing native Ubuntu packages"

apt-get install -y --no-install-recommends \
    openfoam \
    openfoam-examples \
    paraview python3-paraview \
    openmpi-bin \
    libopenmpi-dev \
    gnuplot-nox \
    libgl1-mesa-dri \
    libegl1 \
    libxcb-xinerama0 \
    libxcb-cursor0 \
    xvfb \
    xauth

echo "[OPENFOAM-FIX-V3] Configuring packaged CLI"

cat > /etc/profile.d/skylus-openfoam.sh <<'CONFIG'
export WM_PROJECT=OpenFOAM
export WM_PROJECT_VERSION=1912
export WM_PROJECT_DIR=/usr/share/openfoam
export FOAM_ETC=/usr/share/openfoam/etc

if [ -n "${HOME:-}" ]; then
    export FOAM_RUN="$HOME/OpenFOAM/run"
fi
CONFIG

chmod 644 /etc/profile.d/skylus-openfoam.sh

for RC in \
    /etc/bash.bashrc \
    /home/kasm-default-profile/.bashrc
do
    touch "$RC"

    if ! grep -qF \
        '/etc/profile.d/skylus-openfoam.sh' "$RC"
    then
        echo '. /etc/profile.d/skylus-openfoam.sh' >> "$RC"
    fi
done

cat > /usr/local/bin/openfoam-command <<'CMD'
#!/usr/bin/env bash
set -Eeuo pipefail

source /etc/profile.d/skylus-openfoam.sh

exec "$@"
CMD

chmod 755 /usr/local/bin/openfoam-command

echo "[OPENFOAM-FIX-V3] Native application checks"

for CMD in \
    blockMesh \
    checkMesh \
    simpleFoam \
    icoFoam \
    foamToVTK \
    decomposePar \
    reconstructPar \
    paraview \
    pvpython
do
    command -v "$CMD"
done

openfoam-command blockMesh -help
openfoam-command checkMesh -help
openfoam-command simpleFoam -help

echo "[OPENFOAM-FIX-V3] ParaView validation"

timeout 60s xvfb-run -a \
    env LIBGL_ALWAYS_SOFTWARE=1 \
    paraview --version

echo "[OPENFOAM-FIX-V3] ParaView Python validation"

pvpython -c '
from paraview.simple import Sphere
s = Sphere()
s.UpdatePipeline()
print("ParaView pipeline: PASS")
'

echo "OPENFOAM INSTALLATION: PASS"
