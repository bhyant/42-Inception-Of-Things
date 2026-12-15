#!/bin/bash

set -euo pipefail

export DEBIAN_FRONTEND="noninteractive"

CLUSTER_NAME="iot"
K3S_IMAGE="rancher/k3s:v1.37.3-k3s1"
K8S_VERSION="v1.37"

if [[ "$EUID" -ne 0 || -z "${SUDO_USER:-}" || "${SUDO_USER:-}" == "root" ]]; then
	echo "Error: run this script with sudo from a non-root user" >&2
	exit 1
fi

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

if ! sudo -u "$SUDO_USER" -H k3d cluster get "$CLUSTER_NAME" >/dev/null 2>&1; then
	echo "Creating k3d cluster ${CLUSTER_NAME}"
	sudo -u "$SUDO_USER" -H k3d cluster create "$CLUSTER_NAME" --image "$K3S_IMAGE"
else
	echo "Cluster ${CLUSTER_NAME} already exists"
fi

echo "Installation successful"
echo "Log out and back in to use docker without sudo in a new shell"
