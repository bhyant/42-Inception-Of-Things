#!/bin/bash

set -euo pipefail

export DEBIAN_FRONTEND="noninteractive"

CLUSTER_NAME="p3"
K3S_IMAGE="rancher/k3s:v1.37.3-k3s1"
K8S_VERSION="v1.37"
ARGOCD_VERSION="v3.6.7"
ARGOCD_NAMESPACE="argocd"
APP_NAMESPACE="dev"
APP_PORT=8888

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
APP_MANIFEST="${SCRIPT_DIR}/../confs/application.yaml"

if [[ "$EUID" -ne 0 || -z "${SUDO_USER:-}" || "${SUDO_USER:-}" == "root" ]]; then
	echo "Error: run this script with sudo from a non-root user" >&2
	exit 1
fi

as_user() {
	sudo -u "$SUDO_USER" -H "$@"
}

create_namespace() {
	as_user kubectl create namespace "$1" --dry-run=client -o yaml |
		as_user kubectl apply -f -
}

echo "Installing prerequisites"
apt-get update
apt-get install -y ca-certificates curl gnupg

if ! command -v docker >/dev/null 2>&1; then
	echo "Installing Docker"
	curl -fsSL https://get.docker.com | sh
else
	echo "Docker is already installed"
fi

if ! command -v k3d >/dev/null 2>&1; then
	echo "Installing k3d"
	curl -fsSL https://raw.githubusercontent.com/k3d-io/k3d/main/install.sh | bash
else
	echo "k3d is already installed"
fi

if ! command -v kubectl >/dev/null 2>&1; then
	echo "Installing kubectl ${K8S_VERSION}"
	install -d -m 0755 /etc/apt/keyrings
	curl -fsSL "https://pkgs.k8s.io/core:/stable:/${K8S_VERSION}/deb/Release.key" |
		gpg --dearmor --yes -o /etc/apt/keyrings/kubernetes-apt-keyring.gpg
	chmod 644 /etc/apt/keyrings/kubernetes-apt-keyring.gpg
	echo "deb [signed-by=/etc/apt/keyrings/kubernetes-apt-keyring.gpg] https://pkgs.k8s.io/core:/stable:/${K8S_VERSION}/deb/ /" \
		>/etc/apt/sources.list.d/kubernetes.list
	chmod 644 /etc/apt/sources.list.d/kubernetes.list
	apt-get update
	apt-get install -y kubectl
else
	echo "kubectl is already installed"
fi

if ! grep -qw docker <<<"$(id -nG "$SUDO_USER")"; then
	echo "Adding ${SUDO_USER} to the docker group"
	usermod -aG docker "$SUDO_USER"
else
	echo "${SUDO_USER} is already in the docker group"
fi

if ! as_user k3d cluster get "$CLUSTER_NAME" >/dev/null 2>&1; then
	echo "Creating k3d cluster ${CLUSTER_NAME}"
	as_user k3d cluster create "$CLUSTER_NAME" \
		--image "$K3S_IMAGE" \
		-p "${APP_PORT}:${APP_PORT}@loadbalancer"
else
	echo "Cluster ${CLUSTER_NAME} already exists"
fi

echo "Installing Argo CD ${ARGOCD_VERSION}"
create_namespace "$ARGOCD_NAMESPACE"
as_user kubectl apply -n "$ARGOCD_NAMESPACE" --server-side --force-conflicts \
	-f "https://raw.githubusercontent.com/argoproj/argo-cd/${ARGOCD_VERSION}/manifests/install.yaml"

echo "Waiting for Argo CD to be ready"
as_user kubectl wait --for=condition=Available deployment --all \
	-n "$ARGOCD_NAMESPACE" --timeout=300s
as_user kubectl rollout status statefulset/argocd-application-controller \
	-n "$ARGOCD_NAMESPACE" --timeout=300s

echo "Deploying the application"
create_namespace "$APP_NAMESPACE"
if [[ ! -f "$APP_MANIFEST" ]]; then
	echo "Error: ${APP_MANIFEST} not found" >&2
	exit 1
fi
as_user kubectl apply -n "$ARGOCD_NAMESPACE" -f "$APP_MANIFEST"

echo "Installation successful"
echo
echo "Argo CD UI:"
echo "  kubectl port-forward svc/argocd-server -n ${ARGOCD_NAMESPACE} 8080:443"
echo "  then open https://localhost:8080 (user: admin)"
echo "Argo CD admin password:"
echo "  kubectl get secret argocd-initial-admin-secret -n ${ARGOCD_NAMESPACE} -o jsonpath='{.data.password}' | base64 -d"
echo "Application:"
echo "  curl http://localhost:${APP_PORT}"
echo
echo "Log out and back in to use docker without sudo in a new shell"
