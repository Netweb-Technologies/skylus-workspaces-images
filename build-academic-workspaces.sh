#!/usr/bin/env bash

set -Eeuo pipefail

REGISTRY="harbor.local/skylus-workspaces"
VERSION="1.19.0"
BASE="$REGISTRY/core-cuda-noble:1.19.0"

LOGDIR="$HOME/skylus-academic-build-logs/$(date +%Y%m%d-%H%M%S)"

mkdir -p "$LOGDIR"

APPS=(
    gromacs-academic
    openfoam
    hpc-developer
    ai-foundation
    deep-learning
    generative-ai
)

# Allow individual images to be rebuilt later.
if [[ $# -gt 0 ]]; then
    APPS=("$@")
fi

SUMMARY="$LOGDIR/summary.txt"

touch "$SUMMARY"

sudo -v

echo "========== BUILD STORAGE =========="

df -h
sudo docker system df

echo "========== BASE IMAGE =========="

if ! sudo docker image inspect "$BASE" >/dev/null 2>&1; then
    sudo docker pull "$BASE"
fi

validate_image() {

    local app="$1"
    local image="$2"
    local mode="$3"

    local -a args=()

    if [[ "$mode" == gpu ]]; then
        args+=(--gpus '"device=0"')
    else
        args+=(--runtime=runc)
        args+=(-e NVIDIA_VISIBLE_DEVICES=void)
        args+=(-e CUDA_VISIBLE_DEVICES=-1)
    fi

    sudo docker run --rm -i \
        "${args[@]}" \
        --user 1000 \
        --network none \
        --cpus=4 \
        --memory=12g \
        -e MPLBACKEND=Agg \
        -e HF_HUB_OFFLINE=1 \
        -e TRANSFORMERS_OFFLINE=1 \
        --entrypoint /bin/bash \
        "$image" -s -- "$app" "$mode" <<'TEST'

set -Eeuo pipefail

APP="$1"
MODE="$2"

echo "========== TERMINAL VALIDATION =========="

for CMD in \
    python python3 pip ipython \
    jupyter jupyter-lab jupyter-nbconvert \
    git gcc g++ make curl wget
do
    command -v "$CMD"
done

test "$(id -u)" = 1000
test "$HOME" = /home/kasm-user

echo "========== APPLICATION VALIDATION =========="

"/usr/local/bin/$APP-validate" "$MODE"

echo "========== NOTEBOOK VALIDATION =========="

DIR="$(mktemp -d)"

cp "/opt/skylus/$APP/notebooks/"*.ipynb "$DIR/"

PASS=0
FAIL=0

for NB in "$DIR"/*.ipynb; do

    NAME="$(basename "$NB")"
    START="$(date +%s)"

    if jupyter nbconvert \
        --to notebook \
        --execute \
        --inplace \
        --ExecutePreprocessor.timeout=600 \
        "$NB" > "$NB.log" 2>&1; then

        END="$(date +%s)"

        echo "PASS: $NAME ($((END-START)) seconds)"

        PASS=$((PASS+1))

    else

        echo "FAIL: $NAME"

        tail -n 80 "$NB.log"

        FAIL=$((FAIL+1))

    fi

done

echo "Notebook passes: $PASS"
echo "Notebook failures: $FAIL"

[[ "$PASS" -gt 0 ]]
[[ "$FAIL" -eq 0 ]]

echo "========== CUSTOMER DESKTOP =========="

test -f "/home/kasm-default-profile/Desktop/$APP.desktop"

if find /home/kasm-default-profile/Desktop \
    -maxdepth 1 -iname '*validat*' | grep -q .; then

    echo "ERROR: Customer-visible validation shortcut"
    exit 1
fi

echo "========== BRANDING CONFIGURATION =========="

test -f /etc/profile.d/99-skylus-branding.sh

echo "$APP $MODE VALIDATION: PASS"

TEST
}

for APP in "${APPS[@]}"; do

    IMAGE="$REGISTRY/$APP:$VERSION"
    DOCKERFILE="dockerfile-skylus-workspaces-$APP"

    echo
    echo "================================================"
    echo " BUILDING: $APP"
    echo "================================================"

    if [[ ! -f "$DOCKERFILE" ]]; then
        echo "$APP | FAILED | Missing Dockerfile" |
            tee -a "$SUMMARY"
        continue
    fi

    if ! sudo env DOCKER_BUILDKIT=0 docker build \
        --pull=false \
        -f "$DOCKERFILE" \
        -t "$IMAGE" \
        . 2>&1 | tee "$LOGDIR/$APP-build.log"; then

        echo "$APP | FAILED | Build" |
            tee -a "$SUMMARY"

        continue
    fi

    sudo docker history "$IMAGE" \
        --format 'table {{.Size}}\t{{.CreatedBy}}' \
        > "$LOGDIR/$APP-history.log"

    if ! validate_image "$APP" "$IMAGE" cpu \
        2>&1 | tee "$LOGDIR/$APP-cpu.log"; then

        echo "$APP | FAILED | CPU validation" |
            tee -a "$SUMMARY"

        continue
    fi

    case "$APP" in
        gromacs-academic|hpc-developer|deep-learning|generative-ai)

            if ! validate_image "$APP" "$IMAGE" gpu \
                2>&1 | tee "$LOGDIR/$APP-gpu.log"; then

                echo "$APP | FAILED | GPU validation" |
                    tee -a "$SUMMARY"

                continue
            fi
            ;;
    esac

    echo "========== PUSHING $IMAGE =========="

    if ! sudo docker push "$IMAGE" \
        2>&1 | tee "$LOGDIR/$APP-push.log"; then

        echo "$APP | FAILED | Harbor push" |
            tee -a "$SUMMARY"

        continue
    fi

    echo "$APP | PASS | Built, tested and pushed" |
        tee -a "$SUMMARY"

done

echo
echo "================================================"
echo " ACADEMIC WORKSPACE BUILD SUMMARY"
echo "================================================"

cat "$SUMMARY"

echo
echo "Detailed logs: $LOGDIR"

sudo docker images \
    --format 'table {{.Repository}}\t{{.Tag}}\t{{.Size}}' |
    grep -E 'REPOSITORY|gromacs-academic|openfoam|hpc-developer|ai-foundation|deep-learning|generative-ai'

if grep -q 'FAILED' "$SUMMARY"; then
    exit 1
fi

