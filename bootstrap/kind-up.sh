#!/usr/bin/env bash
# Occitan Stack — KinD cluster bootstrapper
#
# Creates a local KinD Kubernetes cluster with a Docker registry sidecar,
# then connects them so containerd can pull images from localhost:<REGISTRY_PORT>.
#
# Environment variables (export before running):
#   CLUSTER_NAME     KinD cluster name             (default: occitan)
#   REGISTRY_NAME    Local registry container name  (default: occitan-registry)
#   REGISTRY_PORT    Host port for the registry     (default: 5001)
#   KIND_VERSION     Kubernetes node image tag      (default: v1.29.2)
#   ETCD_TMPFS       1 = keep etcd on tmpfs (default), 0 = node disk
#   ETCD_HOST_DIR    tmpfs dir for etcd             (default: /dev/shm/<cluster>-etcd)
#
# Usage:
#   export CLUSTER_NAME=occitan REGISTRY_PORT=5001
#   ./bootstrap/kind-up.sh
#
set -euo pipefail

CLUSTER_NAME="${CLUSTER_NAME:-occitan}"
REGISTRY_NAME="${REGISTRY_NAME:-occitan-registry}"
REGISTRY_PORT="${REGISTRY_PORT:-5001}"
KIND_NODE_IMAGE="kindest/node:${KIND_VERSION:-v1.29.2}"

# ── Preflight: inotify limits ───────────────────────────────────────────────
# kind nodes run as root and share uid 0's inotify pool with the host. With the usual default of 128
# (fs.inotify.max_user_instances) the kubelet cannot create the fsnotify watcher a pod-log follow needs ("too many open
# files"), which breaks `kubectl logs -f` and made nervi's sre-watcher retry about 10 times a second (Occitan#59, #58).
# kind documents 512 (and max_user_watches 524288). This only WARNS: changing it needs root.
if command -v sysctl >/dev/null 2>&1; then
  inst="$(sysctl -n fs.inotify.max_user_instances 2>/dev/null || echo "")"
  if [ -n "${inst}" ] && [ "${inst}" -lt 512 ] 2>/dev/null; then
    echo "WARNING: fs.inotify.max_user_instances=${inst} (< 512). Log follows and the kubelet may fail with 'too many open files'." >&2
    echo "         Raise it (needs sudo), now and persistently:" >&2
    echo "           sudo sysctl fs.inotify.max_user_instances=512" >&2
    echo "           echo 'fs.inotify.max_user_instances=512' | sudo tee /etc/sysctl.d/99-kind-inotify.conf" >&2
    echo "         (WSL2: /etc/sysctl.d is only applied if systemd is enabled; otherwise re-run the first command after each wsl --shutdown.)" >&2
  fi
fi

# ── Registry ────────────────────────────────────────────────────────────────

echo "▶ Local registry '${REGISTRY_NAME}' on port ${REGISTRY_PORT}..."
if docker inspect "${REGISTRY_NAME}" &>/dev/null; then
  echo "  Already running."
else
  docker run -d --restart=always \
    -p "127.0.0.1:${REGISTRY_PORT}:5000" \
    --name "${REGISTRY_NAME}" \
    registry:2
  echo "  Started."
fi

# ── KinD cluster ────────────────────────────────────────────────────────────

# etcd on tmpfs: on WSL2 the disk can stall etcd's fdatasync and destabilise the control
# plane. Trade-off: etcd state is lost when WSL restarts or /dev/shm is cleared; recreate
# the cluster (this script and argocd-bootstrap.sh are idempotent, GitOps restores the rest).
ETCD_HOST_DIR="${ETCD_HOST_DIR:-/dev/shm/${CLUSTER_NAME}-etcd}"
if [ "${ETCD_TMPFS:-1}" = "1" ]; then
  fstype="$(stat -f -c %T "$(dirname "${ETCD_HOST_DIR}")")"
  [ "${fstype}" = "tmpfs" ] || { echo "ERROR: $(dirname "${ETCD_HOST_DIR}") is ${fstype}, not tmpfs (set ETCD_TMPFS=0 to disable)" >&2; exit 1; }
  mkdir -p "${ETCD_HOST_DIR}"
  ETCD_MOUNT="    extraMounts:
      - hostPath: ${ETCD_HOST_DIR}
        containerPath: /var/lib/etcd"
else
  ETCD_MOUNT=""
fi

echo "▶ KinD cluster '${CLUSTER_NAME}'..."
if kind get clusters 2>/dev/null | grep -q "^${CLUSTER_NAME}$"; then
  echo "  Already exists."
else
  cat <<EOF | kind create cluster --name "${CLUSTER_NAME}" --image "${KIND_NODE_IMAGE}" --config=-
kind: Cluster
apiVersion: kind.x-k8s.io/v1alpha4
nodes:
  - role: control-plane
${ETCD_MOUNT}
  - role: worker
  - role: worker
containerdConfigPatches:
  - |-
    [plugins."io.containerd.grpc.v1.cri".registry]
      [plugins."io.containerd.grpc.v1.cri".registry.mirrors]
        [plugins."io.containerd.grpc.v1.cri".registry.mirrors."localhost:${REGISTRY_PORT}"]
          endpoint = ["http://${REGISTRY_NAME}:5000"]
EOF
fi

# ── Connect registry to cluster network ─────────────────────────────────────

echo "▶ Connecting registry to cluster network..."
docker network connect kind "${REGISTRY_NAME}" 2>/dev/null || true

# ── Annotate registry in cluster (standard convention) ──────────────────────

echo "▶ Documenting registry in cluster ConfigMap..."
cat <<EOF | kubectl apply -f -
apiVersion: v1
kind: ConfigMap
metadata:
  name: local-registry-hosting
  namespace: kube-public
data:
  localRegistryHosting.v1: |
    host: "localhost:${REGISTRY_PORT}"
    help: "https://kind.sigs.k8s.io/docs/user/local-registry/"
EOF

echo ""
echo "✓ Cluster '${CLUSTER_NAME}' is ready."
echo "  Registry: localhost:${REGISTRY_PORT}"
echo "  Push images: docker tag <image> localhost:${REGISTRY_PORT}/<name>:<tag> && docker push localhost:${REGISTRY_PORT}/<name>:<tag>"
echo ""
echo "Next: ./bootstrap/argocd-bootstrap.sh"
