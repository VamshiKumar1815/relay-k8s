#!/usr/bin/env bash
set -euo pipefail
k3d cluster create relay --image rancher/k3s:v1.37.4-k3s1 \
  --port '127.0.0.1:9080:80@loadbalancer' --wait --timeout 240s
kubectl config use-context k3d-relay
kubectl wait --for=condition=Ready nodes --all --timeout=180s
