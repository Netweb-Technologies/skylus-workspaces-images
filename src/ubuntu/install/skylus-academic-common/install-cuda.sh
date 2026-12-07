#!/usr/bin/env bash
set -Eeuo pipefail

echo "[CUDA-FIX-V3] Normalizing NVIDIA repository"

REPO="https://developer.download.nvidia.com/compute/cuda/repos/ubuntu2404/x86_64/"
KEYRING="/usr/share/keyrings/cuda-archive-keyring.gpg"

normalize_cuda_repo() {

python3 <<'PY'
from pathlib import Path
import re

target = (
    "developer.download.nvidia.com/"
    "compute/cuda/repos/ubuntu2404/x86_64"
)

root = Path("/etc/apt")

files = [root / "sources.list"]
files += list((root / "sources.list.d").glob("*.list"))
files += list((root / "sources.list.d").glob("*.sources"))

for path in files:

    if not path.is_file():
        continue

    original = path.read_text()

    if target not in original:
        continue

    if path.suffix == ".sources":

        blocks = re.split(r"\n\s*\n", original)

        kept = []

        for block in blocks:

            if target not in block:
                kept.append(block)
                continue

            uris = re.findall(
                r"https?://[^\s]+", block
            )

            if any(target not in uri for uri in uris):
                raise SystemExit(
                    f"Mixed repository stanza: {path}"
                )

        updated = "\n\n".join(kept)

    else:

        updated = "\n".join(
            line for line in original.splitlines()
            if target not in line
        )

    path.write_text(updated.rstrip() + "\n")

    print("Normalized:", path)
PY

}

# Remove inherited repository entries first.
normalize_cuda_repo

echo "[CUDA-FIX-V3] Installing NVIDIA signing key"

curl -fsSL --retry 3 \
    "${REPO}cuda-keyring_1.1-1_all.deb" \
    -o /tmp/cuda-keyring.deb

dpkg -i /tmp/cuda-keyring.deb

rm -f /tmp/cuda-keyring.deb

test -s "$KEYRING"

# Remove any additional entries created by dpkg.
normalize_cuda_repo

printf 'deb [arch=amd64 signed-by=%s] %s /\n' \
    "$KEYRING" "$REPO" \
    > /etc/apt/sources.list.d/skylus-cuda.list

echo "[CUDA-FIX-V3] Final CUDA repository"

cat /etc/apt/sources.list.d/skylus-cuda.list

apt-get update

echo "[CUDA-FIX-V3] Checking toolkit availability"

apt-cache policy cuda-toolkit-12-8

# Repository-only validation for preflight.
if [[ "${1:-}" == "--repo-only" ]]; then

    CANDIDATE="$(apt-cache policy cuda-toolkit-12-8 |
        awk '/Candidate:/ {print $2}')"

    test -n "$CANDIDATE"
    test "$CANDIDATE" != "(none)"

    echo "CUDA REPOSITORY PREFLIGHT: PASS"

    exit 0
fi

echo "[CUDA-FIX-V3] Installing CUDA Toolkit 12.8"

apt-get install -y --no-install-recommends \
    cuda-toolkit-12-8

test -x /usr/local/cuda-12.8/bin/nvcc

/usr/local/cuda-12.8/bin/nvcc --version

echo "CUDA TOOLKIT INSTALLATION: PASS"
