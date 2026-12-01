#!/usr/bin/env bash
set -euo pipefail

echo "=============================================="
echo "   Setting up EX370 Q10 Exam Environment"
echo "=============================================="

if sudo mkdir -p /home/opsadm/data 2>/dev/null; then
  sudo chown -R student:student /home/opsadm
  DATA_DIR="/home/opsadm/data"
else
  mkdir -p "$HOME/data"
  DATA_DIR="$HOME/data"
fi

cat <<'TXT' > "${DATA_DIR}/quotes.txt"
"Live long and prosper." - Spock
"Make it so." - Captain Jean-Luc Picard
TXT

echo "[OK] Sample data created at ${DATA_DIR}/quotes.txt"

oc new-project quotes >/dev/null 2>&1 || oc project quotes

cat <<'YAML' | oc apply -f -
apiVersion: apps/v1
kind: Deployment
metadata:
  name: startrek
  namespace: quotes
spec:
  replicas: 1
  selector:
    matchLabels:
      app: startrek
  template:
    metadata:
      labels:
        app: startrek
    spec:
      containers:
        - name: web
          image: registry.access.redhat.com/ubi9/python-311:latest
          command: ["python3", "-m", "http.server", "8080", "--directory", "/mnt/data"]
          ports:
            - containerPort: 8080
---
apiVersion: v1
kind: Service
metadata:
  name: startrek
  namespace: quotes
spec:
  selector:
    app: startrek
  ports:
    - port: 8080
      targetPort: 8080
---
apiVersion: route.openshift.io/v1
kind: Route
metadata:
  name: startrek
  namespace: quotes
spec:
  to:
    kind: Service
    name: startrek
  port:
    targetPort: 8080
YAML

echo "[OK] Waiting for startrek pod to be Ready..."
oc rollout status deployment/startrek -n quotes --timeout=90s

ROUTE_HOST=$(oc get route startrek -n quotes -o jsonpath='{.spec.host}')
echo "=============================================="
echo "   Q10 Environment Ready!"
echo "   Data Dir : ${DATA_DIR}"
echo "   Route    : http://${ROUTE_HOST}"
echo "=============================================="

