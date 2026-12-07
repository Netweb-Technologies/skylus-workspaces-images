#!/usr/bin/env bash

set -Eeuo pipefail
umask 077

######### Configuration #########

NAMESPACE="${GPU_NAMESPACE:-default}"

LAUNCH_CONFIG="/tmp/gpu_launch_config.json"

GPU_IMAGE="${JUPYTER_GPU_IMAGE:-harbor.local/skylus-workspaces/jupyter-gpu:1.0.0}"

IMAGE_PULL_SECRET="${GPU_IMAGE_PULL_SECRET:-harbor-registry}"

CPU_REQUEST="4"
MEMORY_REQUEST="16Gi"

LOCAL_PORT=8888

CLUSTER_WAIT_TIMEOUT=300
LAUNCH_WAIT_TIMEOUT=120
POD_READY_TIMEOUT=600

SESSION_ID="$(date +%s)-$(openssl rand -hex 4)"
POD_NAME="gpu-jupyter-${SESSION_ID}"

JUPYTER_TOKEN="$(openssl rand -hex 32)"

SESSION_DIR="/tmp/gpu-jupyter"
URL_FILE="${SESSION_DIR}/launch-url"
PORT_FORWARD_LOG="${SESSION_DIR}/port-forward.log"

PORT_FORWARD_PID=""

# Automatic Jupyter file bridge
FILE_BRIDGE_PID=""
FILE_BRIDGE_LOG="${SESSION_DIR}/file-bridge.log"
POD_CREATED=false

mkdir -p "${SESSION_DIR}"
chmod 700 "${SESSION_DIR}"

rm -f "${URL_FILE}"

######### Logging #########

log()
{
    echo "[gpu-jupyter] $*"
}

######### Cleanup #########

cleanup()
{
    local rc=$?

    trap - EXIT INT TERM

    log "Cleaning up Jupyter GPU workspace..."

    # Stop file synchronization before deleting the pod.
    if [[ -n "${FILE_BRIDGE_PID}" ]]; then

        kill "${FILE_BRIDGE_PID}" 2>/dev/null || true
        wait "${FILE_BRIDGE_PID}" 2>/dev/null || true

    fi

    rm -f "${URL_FILE}" "${URL_FILE}.tmp"

    if [[ -n "${PORT_FORWARD_PID}" ]]; then

        kill "${PORT_FORWARD_PID}" 2>/dev/null || true
        wait "${PORT_FORWARD_PID}" 2>/dev/null || true

    fi

    if [[ "${POD_CREATED}" == "true" ]]; then

        log "Deleting GPU pod ${POD_NAME}..."

        kubectl delete pod "${POD_NAME}" \
            --namespace "${NAMESPACE}" \
            --ignore-not-found \
            --wait=false \
            --request-timeout=15s || true

    fi

    log "Cleanup completed."

    exit "${rc}"
}

trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

######### Validate dependencies #########

for cmd in kubectl jq curl openssl; do

    if ! command -v "${cmd}" >/dev/null 2>&1; then

        log "ERROR: Missing required command: ${cmd}"
        exit 1

    fi

done

######### Wait for Kubernetes #########

log "Waiting for Kubernetes API..."

CLUSTER_READY=false

for ((i=0; i<CLUSTER_WAIT_TIMEOUT; i+=2)); do

    if kubectl get pods \
        --namespace "${NAMESPACE}" \
        --request-timeout=5s \
        >/dev/null 2>&1; then

        CLUSTER_READY=true
        break

    fi

    sleep 2

done

if [[ "${CLUSTER_READY}" != "true" ]]; then

    log "ERROR: Kubernetes API is unavailable."
    exit 1

fi

log "Kubernetes API connectivity confirmed."

######### Wait for launch configuration #########

log "Waiting for GPU launch configuration..."

CONFIG_READY=false

for ((i=0; i<LAUNCH_WAIT_TIMEOUT; i++)); do

    if [[ -s "${LAUNCH_CONFIG}" ]] && \
        jq empty "${LAUNCH_CONFIG}" >/dev/null 2>&1; then

        CONFIG_READY=true
        break

    fi

    sleep 1

done

if [[ "${CONFIG_READY}" != "true" ]]; then

    log "ERROR: GPU launch configuration unavailable."
    exit 1

fi

######### Read GPU parameters #########

GPU_VRAM_GB="$(jq -r '.gpu_vram // empty' "${LAUNCH_CONFIG}")"

GPU_COMPUTE="$(jq -r '.gpu_compute // empty' "${LAUNCH_CONFIG}")"

if [[ ! "${GPU_VRAM_GB}" =~ ^[1-9][0-9]?$ ]]; then

    log "ERROR: Invalid GPU VRAM."
    exit 1

fi

if [[ ! "${GPU_COMPUTE}" =~ ^[1-9][0-9]{0,2}$ ]]; then

    log "ERROR: Invalid GPU compute."
    exit 1

fi

if (( GPU_VRAM_GB < 1 || GPU_VRAM_GB > 48 )); then

    log "ERROR: GPU VRAM must be between 1 and 48 GiB."
    exit 1

fi

if (( GPU_COMPUTE < 1 || GPU_COMPUTE > 100 )); then

    log "ERROR: GPU compute must be between 1 and 100."
    exit 1

fi

GPU_VRAM_MIB=$((GPU_VRAM_GB * 1024))

log "========================================"
log "Skylus Jupyter GPU Workspace"
log "========================================"
log "GPU VRAM: ${GPU_VRAM_GB} GiB"
log "GPU Memory: ${GPU_VRAM_MIB} MiB"
log "GPU Compute: ${GPU_COMPUTE}%"
log "CPU: ${CPU_REQUEST}"
log "RAM: ${MEMORY_REQUEST}"
log "========================================"

######### Create Jupyter GPU pod #########

log "Creating Jupyter GPU pod..."

# Mark the creation attempt before contacting Kubernetes,
# so cleanup can also handle an interrupted API response.
POD_CREATED=true

kubectl create -f - <<EOF
apiVersion: v1
kind: Pod

metadata:
  name: ${POD_NAME}
  namespace: ${NAMESPACE}

  labels:
    app: hami-jupyter
    gpu-workspace: "true"
    workspace-type: jupyter
    session-id: "${SESSION_ID}"

spec:
  schedulerName: hami-scheduler
  runtimeClassName: nvidia

  imagePullSecrets:
    - name: ${IMAGE_PULL_SECRET}

  restartPolicy: Never

  automountServiceAccountToken: false

  terminationGracePeriodSeconds: 10

  containers:
    - name: jupyter

      image: ${GPU_IMAGE}
      imagePullPolicy: IfNotPresent

      env:
        - name: JUPYTER_TOKEN
          value: "${JUPYTER_TOKEN}"

      ports:
        - name: jupyter
          containerPort: 8888
          protocol: TCP

      readinessProbe:
        tcpSocket:
          port: 8888
        initialDelaySeconds: 5
        periodSeconds: 3

      resources:
        requests:
          cpu: "${CPU_REQUEST}"
          memory: "${MEMORY_REQUEST}"
          nvidia.com/gpu: "1"
          nvidia.com/gpumem: "${GPU_VRAM_MIB}"
          nvidia.com/gpucores: "${GPU_COMPUTE}"

        limits:
          cpu: "${CPU_REQUEST}"
          memory: "${MEMORY_REQUEST}"
          nvidia.com/gpu: "1"
          nvidia.com/gpumem: "${GPU_VRAM_MIB}"
          nvidia.com/gpucores: "${GPU_COMPUTE}"

      volumeMounts:
        - name: shared-memory
          mountPath: /dev/shm

  volumes:
    - name: shared-memory
      emptyDir:
        medium: Memory
        sizeLimit: 4Gi
EOF

######### Wait for GPU pod #########

log "Waiting for HAMi GPU allocation..."

if ! kubectl wait \
    --namespace "${NAMESPACE}" \
    --for=condition=Ready \
    "pod/${POD_NAME}" \
    --timeout="${POD_READY_TIMEOUT}s"; then

    log "ERROR: GPU pod did not become ready."

    kubectl get pod "${POD_NAME}" \
        --namespace "${NAMESPACE}" -o wide || true

    exit 1

fi

######### Verify HAMi binding #########

BIND_PHASE="$(
    kubectl get pod "${POD_NAME}" \
        --namespace "${NAMESPACE}" \
        -o jsonpath='{.metadata.annotations.hami\.io/bind-phase}'
)"

if [[ "${BIND_PHASE}" != "success" ]]; then

    log "ERROR: HAMi allocation was not completed."
    log "HAMi bind phase: ${BIND_PHASE}"
    exit 1

fi

log "HAMi allocation successful."

######### Start local port forwarding #########

log "Starting Jupyter port-forward tunnel..."

kubectl port-forward \
    --namespace "${NAMESPACE}" \
    --address 127.0.0.1 \
    "pod/${POD_NAME}" \
    "${LOCAL_PORT}:8888" \
    > "${PORT_FORWARD_LOG}" 2>&1 &

PORT_FORWARD_PID=$!

######### Validate Jupyter API #########

JUPYTER_READY=false

for ((i=0; i<60; i++)); do

    if ! kill -0 "${PORT_FORWARD_PID}" 2>/dev/null; then

        log "ERROR: Port forwarding stopped."

        cat "${PORT_FORWARD_LOG}"

        exit 1

    fi

    if curl -fsS \
        --max-time 3 \
        -H "Authorization: token ${JUPYTER_TOKEN}" \
        "http://127.0.0.1:${LOCAL_PORT}/api/status" \
        >/dev/null 2>&1; then

        JUPYTER_READY=true
        break

    fi

    sleep 1

done

if [[ "${JUPYTER_READY}" != "true" ]]; then

    log "ERROR: Jupyter API is unavailable."
    exit 1

fi

######### Initialize workspace file folders #########

log "Initializing Jupyter Uploads and Downloads..."

kubectl exec     --namespace "${NAMESPACE}"     "${POD_NAME}"     -c jupyter     -- mkdir -p /workspace/Uploads /workspace/Downloads

mkdir -p /home/kasm-user/Uploads
mkdir -p /home/kasm-user/Downloads

######### Start automatic file bridge #########

log "Starting automatic file synchronization..."

python3 /usr/local/bin/file_bridge.py     "${NAMESPACE}"     "${POD_NAME}"     > "${FILE_BRIDGE_LOG}" 2>&1 &

FILE_BRIDGE_PID=$!

sleep 2

if ! kill -0 "${FILE_BRIDGE_PID}" 2>/dev/null; then

    log "ERROR: File bridge failed to start."
    cat "${FILE_BRIDGE_LOG}"
    exit 1

fi

log "Automatic file bridge started."

######### Publish authenticated launch URL #########

printf '%s\n' \
    "http://127.0.0.1:${LOCAL_PORT}/lab?token=${JUPYTER_TOKEN}" \
    > "${URL_FILE}.tmp"

chmod 600 "${URL_FILE}.tmp"

mv "${URL_FILE}.tmp" "${URL_FILE}"

######### Workspace ready #########

log "========================================"
log "Jupyter GPU workspace is ready."
log "========================================"
log "Pod: ${POD_NAME}"
log "GPU VRAM: ${GPU_VRAM_GB} GiB"
log "GPU compute: ${GPU_COMPUTE}%"
log "Local port: ${LOCAL_PORT}"
log "Automatic authentication enabled."
log "========================================"

######### Maintain GPU session #########

while true; do

    if ! kill -0 "${PORT_FORWARD_PID}" 2>/dev/null; then

        log "ERROR: Jupyter tunnel disconnected."
        exit 1

    fi

    # Restart the file bridge if it exits unexpectedly.
    if ! kill -0 "${FILE_BRIDGE_PID}" 2>/dev/null; then

        log "Restarting file bridge..."

        wait "${FILE_BRIDGE_PID}" 2>/dev/null || true

        python3 /usr/local/bin/file_bridge.py             "${NAMESPACE}"             "${POD_NAME}"             >> "${FILE_BRIDGE_LOG}" 2>&1 &

        FILE_BRIDGE_PID=$!

    fi

    sleep 3

done
