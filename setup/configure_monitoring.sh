#!/usr/bin/env bash
# Session 5: Prometheus scrapes Jenkins, Grafana shows dashboard 9964. Safe to run again.
# In WSL:  sudo bash /mnt/d/Personal/devops/projet/setup/configure_monitoring.sh
set -euo pipefail
HOST_IP=172.17.0.1
CREDS=/root/devops-credentials.txt; touch $CREDS; chmod 600 $CREDS

# Unstable connection: retry the downloads (finished layers are kept)
pull() { docker image inspect "$1" >/dev/null 2>&1 && return; for i in 1 2 3 4 5; do docker pull -q "$1" && return; echo "download interrupted, retry $i"; sleep 10; done; return 1; }
pull prom/prometheus; pull grafana/grafana

docker inspect prometheus >/dev/null 2>&1 || docker run -d --name prometheus -p 9090:9090 prom/prometheus >/dev/null
docker start prometheus >/dev/null
# Same addition as prometheus.yml.txt, with the address that works from a container on this machine
if ! docker exec prometheus grep -q 'job_name: jenkins' /etc/prometheus/prometheus.yml; then
  docker exec -i prometheus tee -a /etc/prometheus/prometheus.yml >/dev/null <<EOF
  - job_name: jenkins
    metrics_path: /prometheus/
    static_configs:
      - targets: ['$HOST_IP:8080']
EOF
  docker exec prometheus promtool check config /etc/prometheus/prometheus.yml
  docker restart prometheus >/dev/null
fi

docker inspect grafana >/dev/null 2>&1 || docker run -d --name grafana -p 3000:3000 -v grafana-data:/var/lib/grafana grafana/grafana >/dev/null
docker start grafana >/dev/null
for i in $(seq 60); do curl -s localhost:3000/api/health | grep -q '"ok"' && break; sleep 2; done
if ! grep -q '^GRAFANA_PASSWORD=' $CREDS; then
  p="Grafana-$(openssl rand -hex 8)"
  docker exec grafana grafana cli admin reset-admin-password "$p" >/dev/null
  echo "GRAFANA_PASSWORD=$p" >> $CREDS
fi
. $CREDS
g() { curl -fsS -u "admin:$GRAFANA_PASSWORD" -H 'Content-Type: application/json' "$@"; }
g localhost:3000/api/datasources/name/Prometheus >/dev/null 2>&1 || g -X POST localhost:3000/api/datasources \
  -d "{\"name\":\"Prometheus\",\"type\":\"prometheus\",\"uid\":\"prometheus\",\"access\":\"proxy\",\"url\":\"http://$HOST_IP:9090\",\"isDefault\":true}" >/dev/null
curl -fsSL https://grafana.com/api/dashboards/9964/revisions/latest/download -o /tmp/9964.json
python3 - <<'P'
import json
d = json.load(open('/tmp/9964.json')); d['id'] = None
inputs = [{"name": i["name"], "type": i["type"], "pluginId": i.get("pluginId", ""), "value": "prometheus"} for i in d.get("__inputs", [])]
json.dump({"dashboard": d, "overwrite": True, "inputs": inputs}, open('/tmp/9964-import.json', 'w'))
P
g -X POST localhost:3000/api/dashboards/import -d @/tmp/9964-import.json | head -c 300; echo
rm -f /tmp/9964*.json
