#!/usr/bin/env bash
# Starts everything after a PC restart. Leave the window open: WSL stops when nothing uses it.
# From PowerShell:  wsl -d devops-esprit -- bash /mnt/d/Personal/devops/projet/setup/start_all.sh
sudo systemctl start docker jenkins
docker start sonarqube prometheus grafana registry >/dev/null && echo "containers started"
bash "$(dirname "$0")/configure_kubernetes.sh" >/tmp/k8s-start.log 2>&1 && echo "Minikube started" || tail -5 /tmp/k8s-start.log
minikube update-context >/dev/null 2>&1   # avoids the "Misconfigured" warning of "minikube status"
sudo bash "$(dirname "$0")/local_git_repo.sh" >/dev/null 2>&1 && echo "local git server started"
check() { for i in $(seq 60); do [ "$(curl -s -m 4 -o /dev/null -w '%{http_code}' "$2")" = 200 ] && { echo "OK    $1  $3"; return; }; sleep 2; done; echo "NOT READY  $1  $3"; }
check Jenkins    localhost:8080/login            http://localhost:8080 &
check SonarQube  localhost:9000                  http://localhost:9000 &
check Prometheus localhost:9090/-/ready          http://localhost:9090 &
check Grafana    localhost:3000/api/health       http://localhost:3000 &
check App        localhost:30080/entreprise/all  http://localhost:30080 &
wait
sync; echo 3 | sudo tee /proc/sys/vm/drop_caches >/dev/null   # gives unused memory back to Windows (needed for the Vagrant VM)
[ -t 0 ] && { echo "Keep this window open while you work (type exit to stop)."; exec bash; }
exit 0
