#!/usr/bin/env bash

set -Eeuo pipefail

NAMESPACE="default"
LAUNCH_CONFIG="/tmp/gpu_launch_config.json"
GPU_IMAGE="nvidia/cuda:12.4.1-devel-ubuntu22.04"

CPU_REQUEST="4"
MEMORY_REQUEST="16Gi"

KUBECTL_WAIT_TIMEOUT=600
KUBECTL_WAIT_INTERVAL=2
CLUSTER_WAIT_TIMEOUT=300
LAUNCH_WAIT_TIMEOUT=120
POD_READY_TIMEOUT=600

SESSION_ID="$(date +%s)-$(openssl rand -hex 3)"
POD_NAME="gpu-ssh-${SESSION_ID}"

SSH_DIR="/tmp/${POD_NAME}-ssh"
SSH_PRIVATE_KEY="${SSH_DIR}/id_ed25519"
SSH_PUBLIC_KEY="${SSH_PRIVATE_KEY}.pub"

PORT_FORWARD_LOG="/tmp/${POD_NAME}-port-forward.log"
SESSION_LOG="/tmp/${POD_NAME}-provisioning.log"

PORT_FORWARD_PID=""
LOCAL_SSH_PORT=""

# Show output in the terminal and save it to a log.
exec > >(tee -a "${SESSION_LOG}") 2>&1

cleanup() {
    local exit_code=$?

    trap - EXIT INT TERM

    echo
    echo "Cleaning up GPU session..."

    if [[ -n "${PORT_FORWARD_PID}" ]] &&
       kill -0 "${PORT_FORWARD_PID}" 2>/dev/null; then
        kill "${PORT_FORWARD_PID}" 2>/dev/null || true
        wait "${PORT_FORWARD_PID}" 2>/dev/null || true
    fi

    if command -v kubectl >/dev/null 2>&1; then
        kubectl delete pod "${POD_NAME}" \
            --namespace "${NAMESPACE}" \
            --ignore-not-found \
            --wait=false || true
    fi

    rm -rf "${SSH_DIR}"

    echo "GPU session cleanup completed."
    echo "Provisioning log: ${SESSION_LOG}"

    exit "${exit_code}"
}

trap cleanup EXIT INT TERM

echo "=================================================="
echo "GPU workspace provisioning"
echo "=================================================="
echo

KUBECTL_WAITED=0

until command -v kubectl >/dev/null 2>&1; do
    if (( KUBECTL_WAITED >= KUBECTL_WAIT_TIMEOUT )); then
        echo
        exit 1
    fi

    printf "\rWaiting for kubectl... %d seconds" "${KUBECTL_WAITED}"

    sleep "${KUBECTL_WAIT_INTERVAL}"
    KUBECTL_WAITED=$((KUBECTL_WAITED + KUBECTL_WAIT_INTERVAL))

    hash -r
done

echo


CLUSTER_WAITED=0

until kubectl get nodes >/dev/null 2>&1; do
    if (( CLUSTER_WAITED >= CLUSTER_WAIT_TIMEOUT )); then
        echo
   
        exit 1
    fi

    printf "\rWaiting for Kubernetes API... %d seconds" \
        "${CLUSTER_WAITED}"

    sleep 2
    CLUSTER_WAITED=$((CLUSTER_WAITED + 2))
done

echo
echo "GPU connectivity confirmed."

for REQUIRED_COMMAND in \
    jq \
    ssh \
    ssh-keygen \
    openssl \
    python3 \
    timeout \
    seq; do

    if ! command -v "${REQUIRED_COMMAND}" >/dev/null 2>&1; then
        echo "Required command is unavailable: ${REQUIRED_COMMAND}"
        exit 1
    fi
done

echo
echo "Waiting for launch configuration..."

LAUNCH_WAITED=0

until [[ -s "${LAUNCH_CONFIG}" ]]; do
    if (( LAUNCH_WAITED >= LAUNCH_WAIT_TIMEOUT )); then
        echo
        echo "Launch configuration was not created:"
        echo "${LAUNCH_CONFIG}"
        exit 1
    fi

    printf "\rWaiting for launch configuration... %d seconds" \
        "${LAUNCH_WAITED}"

    sleep 2
    LAUNCH_WAITED=$((LAUNCH_WAITED + 2))
done

echo
echo "Launch configuration found."

if ! jq empty "${LAUNCH_CONFIG}" >/dev/null 2>&1; then
    echo "Launch configuration contains invalid JSON:"
    cat "${LAUNCH_CONFIG}"
    exit 1
fi

GPU_VRAM_GB="$(
    jq -r '.gpu_vram // empty' "${LAUNCH_CONFIG}"
)"

GPU_COMPUTE="$(
    jq -r '.gpu_compute // empty' "${LAUNCH_CONFIG}"
)"

if [[ ! "${GPU_VRAM_GB}" =~ ^[0-9]+$ ]]; then
    echo "Invalid GPU VRAM value: ${GPU_VRAM_GB}"
    exit 1
fi

if [[ ! "${GPU_COMPUTE}" =~ ^[0-9]+$ ]]; then
    echo "Invalid GPU compute value: ${GPU_COMPUTE}"
    exit 1
fi

if (( GPU_VRAM_GB < 1 || GPU_VRAM_GB > 48 )); then
    echo "GPU VRAM must be between 1 GB and 48 GB."
    exit 1
fi

if (( GPU_COMPUTE < 1 || GPU_COMPUTE > 100 )); then
    echo "GPU compute must be between 1 and 100 percent."
    exit 1
fi

GPU_VRAM_MIB=$((GPU_VRAM_GB * 1024))

echo
echo "Requested workspace resources:"
echo "  VRAM:    ${GPU_VRAM_GB} GB (${GPU_VRAM_MIB} MiB)"
echo "  Compute: ${GPU_COMPUTE}%"
echo

mkdir -p "${SSH_DIR}"
chmod 700 "${SSH_DIR}"

echo "Generating GPU credentials..."

ssh-keygen \
    -q \
    -t ed25519 \
    -N "" \
    -f "${SSH_PRIVATE_KEY}"

SSH_AUTHORIZED_KEY="$(cat "${SSH_PUBLIC_KEY}")"

echo "Creating GPU Workspaces..."

kubectl apply -f - <<EOF
apiVersion: v1
kind: Pod

metadata:
  name: ${POD_NAME}
  namespace: ${NAMESPACE}
  labels:
    app: hami-ssh-vgpu
    gpu-workspace: "true"
    session-id: "${SESSION_ID}"

spec:
  restartPolicy: Always
  schedulerName: hami-scheduler
  runtimeClassName: nvidia
  terminationGracePeriodSeconds: 5

  containers:
    - name: cuda
      image: ${GPU_IMAGE}
      imagePullPolicy: IfNotPresent

      env:
        - name: SSH_AUTHORIZED_KEY
          value: "${SSH_AUTHORIZED_KEY}"

      command:
        - /bin/bash
        - -c
        - |
          set -Eeuo pipefail

          export DEBIAN_FRONTEND=noninteractive

          echo "Capturing environment..."

          env |
            grep -E '^(CUDA_DEVICE_MEMORY_LIMIT(_[0-9]+)?|CUDA_DEVICE_SM_LIMIT(_[0-9]+)?|CUDA_DEVICE_MEMORY_SHARED_CACHE|CUDA_OVERSUBSCRIBE|CUDA_DISABLE_CONTROL|HAMI_[A-Za-z0-9_]*)=' \
            > /tmp/hami-environment || true

          echo "Updating package repositories..."
          apt-get update

          echo "Installing OpenSSH server..."

          apt-get install -y --no-install-recommends \
            openssh-server \
            sudo \
            ca-certificates \
            locales

          mkdir -p /run/sshd
          mkdir -p /etc/ssh/sshd_config.d

          echo "Configuring locale..."

          sed -i \
            's/^# *en_US.UTF-8 UTF-8/en_US.UTF-8 UTF-8/' \
            /etc/locale.gen

          locale-gen en_US.UTF-8

          update-locale \
            LANG=en_US.UTF-8 \
            LC_ALL=en_US.UTF-8

          if ! id gpuuser >/dev/null 2>&1; then
            useradd \
              --create-home \
              --shell /bin/bash \
              gpuuser
          fi

          mkdir -p /home/gpuuser/.ssh

          printf '%s\n' "\${SSH_AUTHORIZED_KEY}" \
            > /home/gpuuser/.ssh/authorized_keys

          chmod 700 /home/gpuuser/.ssh
          chmod 600 /home/gpuuser/.ssh/authorized_keys
          chown -R gpuuser:gpuuser /home/gpuuser/.ssh

          printf '%s\n' \
            "gpuuser ALL=(ALL) NOPASSWD:ALL" \
            > /etc/sudoers.d/gpuuser

          chmod 440 /etc/sudoers.d/gpuuser

          printf '%s\n' \
            "PasswordAuthentication no" \
            "PermitRootLogin no" \
            "PubkeyAuthentication yes" \
            "AllowUsers gpuuser" \
            "UsePAM yes" \
            > /etc/ssh/sshd_config.d/gpu-workspace.conf

          ssh-keygen -A

          echo "Persisting environment for SSH sessions..."

          touch /etc/environment

          if [[ -s /tmp/hami-environment ]]; then
            cat \
              /etc/environment \
              /tmp/hami-environment |
              awk -F= '!seen[\$1]++' \
              > /tmp/environment.new

            cat /tmp/environment.new > /etc/environment
          else
            echo "Warning: No environment variables were found."
          fi

          printf '%s\n' \
            "LANG=en_US.UTF-8" \
            "LC_ALL=en_US.UTF-8" \
            >> /etc/environment

          awk -F= '!seen[\$1]++' \
            /etc/environment \
            > /tmp/environment.deduplicated

          cat /tmp/environment.deduplicated \
            > /etc/environment

          chmod 644 /etc/environment

          if ! grep -q 'pam_env.so' /etc/pam.d/sshd; then
            printf '%s\n' \
              'session required pam_env.so' \
              >> /etc/pam.d/sshd
          fi

          printf '%s\n' \
            'export PATH=/usr/local/cuda/bin:\$PATH' \
            'export LD_LIBRARY_PATH=/usr/local/cuda/lib64:\${LD_LIBRARY_PATH:-}' \
            > /etc/profile.d/cuda-workspace.sh

          chmod 644 /etc/profile.d/cuda-workspace.sh

          echo "Environment available to SSH sessions:"

          grep -E \
            '^(CUDA_DEVICE_MEMORY_LIMIT|CUDA_DEVICE_SM_LIMIT|CUDA_DEVICE_MEMORY_SHARED_CACHE|CUDA_OVERSUBSCRIBE|CUDA_DISABLE_CONTROL|HAMI_|LANG=|LC_ALL=)' \
            /etc/environment || true

          echo "Validating SSH configuration..."
          /usr/sbin/sshd -t

          echo "Starting SSH server..."
          exec /usr/sbin/sshd -D -e

      ports:
        - name: ssh
          containerPort: 22
          protocol: TCP

      readinessProbe:
        tcpSocket:
          port: 22
        initialDelaySeconds: 2
        periodSeconds: 2
        timeoutSeconds: 1
        failureThreshold: 180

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
EOF

echo

echo "Waiting for GPU scheduling and initialization..."
echo

POD_WAITED=0

while true; do
    if (( POD_WAITED >= POD_READY_TIMEOUT )); then
        echo
        echo "Timed out waiting for the GPU pod."

        kubectl describe pod "${POD_NAME}" \
            --namespace "${NAMESPACE}" || true

        kubectl logs "${POD_NAME}" \
            --namespace "${NAMESPACE}" || true

        exit 1
    fi

    POD_PHASE="$(
        kubectl get pod "${POD_NAME}" \
            --namespace "${NAMESPACE}" \
            -o jsonpath='{.status.phase}' \
            2>/dev/null || true
    )"

    READY="$(
        kubectl get pod "${POD_NAME}" \
            --namespace "${NAMESPACE}" \
            -o jsonpath='{.status.containerStatuses[0].ready}' \
            2>/dev/null || true
    )"

    WAITING_REASON="$(
        kubectl get pod "${POD_NAME}" \
            --namespace "${NAMESPACE}" \
            -o jsonpath='{.status.containerStatuses[0].state.waiting.reason}' \
            2>/dev/null || true
    )"

    printf "\rPod phase: %-18s Ready: %-5s Reason: %-25s" \
        "${POD_PHASE:-Unknown}" \
        "${READY:-false}" \
        "${WAITING_REASON:-Initializing}"

    if [[ "${READY}" == "true" ]]; then
        break
    fi

    if [[ "${POD_PHASE}" == "Failed" ]]; then
        echo
        echo "GPU pod entered Failed state."

        kubectl describe pod "${POD_NAME}" \
            --namespace "${NAMESPACE}" || true

        kubectl logs "${POD_NAME}" \
            --namespace "${NAMESPACE}" || true

        exit 1
    fi

    sleep 2
    POD_WAITED=$((POD_WAITED + 2))
done

echo
echo
echo "GPU is Ready."

echo
echo "Allocation:"

kubectl get pod "${POD_NAME}" \
    --namespace "${NAMESPACE}" \
    -o jsonpath='CPU: {.spec.containers[0].resources.limits.cpu}{"\n"}Memory: {.spec.containers[0].resources.limits.memory}{"\n"}GPU: {.spec.containers[0].resources.limits.nvidia\.com/gpu}{"\n"}GPU memory: {.spec.containers[0].resources.limits.nvidia\.com/gpumem} MiB{"\n"}GPU compute: {.spec.containers[0].resources.limits.nvidia\.com/gpucores}%{"\n"}'

echo
echo "Allocation annotation:"

HAMI_ALLOCATION="$(
    kubectl get pod "${POD_NAME}" \
        --namespace "${NAMESPACE}" \
        -o jsonpath='{.metadata.annotations.hami\.io/vgpu-devices-allocated}' \
        2>/dev/null || true
)"

if [[ -n "${HAMI_ALLOCATION}" ]]; then
    echo "${HAMI_ALLOCATION}"
else
    echo "Warning: Environment allocation annotation was not found."
fi

LOCAL_SSH_PORT="$(
python3 - <<'PY'
import socket

sock = socket.socket()
sock.bind(("127.0.0.1", 0))
print(sock.getsockname()[1])
sock.close()
PY
)"

echo
echo "Starting SSH tunnel on local port ${LOCAL_SSH_PORT}..."

kubectl port-forward \
    --namespace "${NAMESPACE}" \
    "pod/${POD_NAME}" \
    "${LOCAL_SSH_PORT}:22" \
    >"${PORT_FORWARD_LOG}" 2>&1 &

PORT_FORWARD_PID=$!

SSH_PORT_READY=false

for ATTEMPT in $(seq 1 60); do
    if ! kill -0 "${PORT_FORWARD_PID}" 2>/dev/null; then
        echo
        echo "port-forward stopped unexpectedly."
        cat "${PORT_FORWARD_LOG}" || true
        exit 1
    fi

    if timeout 1 bash -c \
        "</dev/tcp/127.0.0.1/${LOCAL_SSH_PORT}" \
        2>/dev/null; then

        SSH_PORT_READY=true
        break
    fi

    printf "\rWaiting for SSH tunnel... %d/60" "${ATTEMPT}"
    sleep 1
done

echo

if [[ "${SSH_PORT_READY}" != "true" ]]; then
    echo "SSH port did not become reachable."
    cat "${PORT_FORWARD_LOG}" || true
    exit 1
fi

echo "Validating SSH authentication..."

SSH_AUTH_READY=false

for ATTEMPT in $(seq 1 30); do
    if ssh \
        -i "${SSH_PRIVATE_KEY}" \
        -p "${LOCAL_SSH_PORT}" \
        -o BatchMode=yes \
        -o ConnectTimeout=3 \
        -o IdentitiesOnly=yes \
        -o StrictHostKeyChecking=no \
        -o UserKnownHostsFile=/dev/null \
        gpuuser@127.0.0.1 \
        "true" >/dev/null 2>&1; then

        SSH_AUTH_READY=true
        break
    fi

    sleep 2
done

if [[ "${SSH_AUTH_READY}" != "true" ]]; then
    echo "SSH authentication did not become ready."

    kubectl logs "${POD_NAME}" \
        --namespace "${NAMESPACE}" || true

    exit 1
fi

echo
echo "Checking Env visibility through SSH..."

SSH_GPU_OUTPUT="$(
    ssh \
        -i "${SSH_PRIVATE_KEY}" \
        -p "${LOCAL_SSH_PORT}" \
        -o BatchMode=yes \
        -o ConnectTimeout=5 \
        -o IdentitiesOnly=yes \
        -o StrictHostKeyChecking=no \
        -o UserKnownHostsFile=/dev/null \
        gpuuser@127.0.0.1 \
        'nvidia-smi --query-gpu=memory.total --format=csv,noheader,nounits' \
        2>/dev/null || true
)"

SSH_GPU_MEMORY="$(
    printf '%s\n' "${SSH_GPU_OUTPUT}" |
        grep -E '^[[:space:]]*[0-9]+[[:space:]]*$' |
        tail -n 1 |
        tr -d '[:space:]'
)"

if [[ "${SSH_GPU_MEMORY}" == "${GPU_VRAM_MIB}" ]]; then
    echo "memory limit is visible through SSH: ${SSH_GPU_MEMORY} MiB"
else
    echo "Warning: SSH reported GPU memory as:"
    printf '%s\n' "${SSH_GPU_OUTPUT}"
    echo "Expected approximately: ${GPU_VRAM_MIB} MiB"
fi

echo
echo "=================================================="
echo "GPU workspace is ready"
echo "=================================================="
echo "Pod:         ${POD_NAME}"
echo "CPU:         ${CPU_REQUEST}"
echo "Memory:      ${MEMORY_REQUEST}"
echo "GPU VRAM:    ${GPU_VRAM_GB} GB"
echo "GPU compute: ${GPU_COMPUTE}%"
echo "=================================================="
echo
echo "Connecting to the GPU workspace..."
echo

ssh \
    -tt \
    -i "${SSH_PRIVATE_KEY}" \
    -p "${LOCAL_SSH_PORT}" \
    -o IdentitiesOnly=yes \
    -o StrictHostKeyChecking=no \
    -o UserKnownHostsFile=/dev/null \
    -o ServerAliveInterval=30 \
    -o ServerAliveCountMax=3 \
    gpuuser@127.0.0.1