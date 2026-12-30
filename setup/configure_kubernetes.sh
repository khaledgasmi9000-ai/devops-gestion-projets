#!/usr/bin/env bash
# Sessions 6-7: starts Minikube and gives Jenkins access to it. Safe to run again.
# In WSL, as user devops (not root):  bash /mnt/d/Personal/devops/projet/setup/configure_kubernetes.sh
set -euo pipefail
HOST_IP=172.17.0.1
# Unstable connection: get the Minikube base image with Docker first (retries keep the finished parts)
BASE=$(minikube start --help | grep -o "gcr.io/k8s-minikube/kicbase:[^']*" | sed -n 1p)
for i in $(seq 8); do docker image inspect "$BASE" >/dev/null 2>&1 && break; timeout 300 docker pull -q "$BASE" || { echo "download interrupted, retry $i"; sleep 5; }; done
# --ports: makes the NodePorts reachable from Windows (http://localhost:30080 and :30081)
# --insecure-registry: only for the local test registry, not needed with Docker Hub
minikube status >/dev/null 2>&1 || minikube start --driver=docker --cpus=2 --memory=4096 --disk-size=20g \
  --ports=30080:30080,30081:30081 --insecure-registry="$HOST_IP:5000"
docker inspect registry >/dev/null 2>&1 || docker run -d --name registry --restart unless-stopped -p 5000:5000 registry:2 >/dev/null
docker start registry >/dev/null
# Inside Minikube, 172.17.0.1 is its own Docker bridge: send that registry name to this machine's address on the Minikube network
GW=$(docker network inspect minikube -f '{{(index .IPAM.Config 0).Gateway}}')
printf 'server = "http://%s:5000"\n\n[host."http://%s:5000"]\n  capabilities = ["pull", "resolve"]\n' "$GW" "$GW" > /tmp/hosts.toml
minikube cp /tmp/hosts.toml "/etc/containerd/certs.d/$HOST_IP:5000/hosts.toml" 2>/dev/null \
  || minikube ssh -- "echo $(base64 -w0 /tmp/hosts.toml) | base64 -d | sudo tee '/etc/containerd/certs.d/$HOST_IP:5000/hosts.toml'" >/dev/null
kubectl get nodes
kubectl get pods -n kube-system
# Self-contained kubeconfig, loaded into Jenkins as the secret file "kubeconfig" by configure_jenkins_sonar.sh
( umask 077; kubectl config view --minify --flatten > /tmp/kubeconfig.new )
# Jenkins uses the fixed address of Minikube: the 127.0.0.1 port changes at every start
sed -i "s#server: https://.*#server: https://$(minikube ip):8443#" /tmp/kubeconfig.new
sudo install -m 600 -o jenkins -g jenkins /tmp/kubeconfig.new /tmp/kubeconfig; rm /tmp/kubeconfig.new
