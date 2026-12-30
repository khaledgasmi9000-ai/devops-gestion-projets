#!/usr/bin/env bash
# Stops everything cleanly and frees the memory (about 15 GB). Data is kept.
# From PowerShell:  wsl -d devops-esprit -- bash /mnt/d/Personal/devops/projet/setup/stop_all.sh ; wsl --terminate devops-esprit
minikube stop
docker stop grafana prometheus sonarqube registry
sudo systemctl stop jenkins
echo "Everything is stopped."
