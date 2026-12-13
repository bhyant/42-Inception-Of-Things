#!/bin/bash

set -euo pipefail

export DEBIAN_FRONTEND="noninteractive"

PRIVATE_IFACE=$(ip -o -4 addr show | grep -F "${IP_VM}/" | awk '{print $2}' || true)
TIMEOUT=60
ELAPSED=0

if [ -z "$PRIVATE_IFACE" ]; then
	echo "Error: No interface with this IP: ${IP_VM}" >&2
	exit 1
fi

if ! command -v k3s >/dev/null 2>&1; then
	echo "K3s installation tools verification"
	if ! command -v curl >/dev/null 2>&1; then
		echo "Curl not installed, downloading curl with apt-get"
		apt-get update
		apt-get install curl -y
	else
		echo "Curl is already installed"
	fi
	echo "Installation of k3s"
	curl -sfL https://get.k3s.io | INSTALL_K3S_EXEC="server --flannel-iface $PRIVATE_IFACE --node-ip $IP_VM --write-kubeconfig-mode 644" sh
else
	echo "K3s is already installed"
fi

while ! kubectl get --raw /readyz >/dev/null 2>&1; do
	if ((ELAPSED >= TIMEOUT)); then
		echo "Error: K3s Api is not up after ${TIMEOUT}s" >&2
		exit 1
	fi
	sleep 1
	((ELAPSED++)) || true
done

kubectl apply -f /home/vagrant/confs/

kubectl wait --for=condition=Available deployment --all --timeout=180s

echo "Install successful, server is ready"
