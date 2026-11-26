#!/usr/bin/env bash
# Q6 Creation Script: Deploys 'dashy' in CrashLoopBackOff (missing /data PVC) in project 'dashy'

set -euo pipefail

PROJECT="dashy"
APP_NAME="dashy"
BUILD_NAME="dashy-app"
BUILD_DIR="$HOME/q6-app"

cd "$HOME"

if ! oc whoami &>/dev/null; then
	    oc login -u admin -p redhatocp https://api.ocp4.example.com:6443
fi

APPS_DOMAIN=$(oc get ingresses.config/cluster -o jsonpath='{.spec.domain}' 2>/dev/null || echo "apps.ocp4.example.com")
RBD_SC=$(oc get sc -o jsonpath='{range .items[*]}{.metadata.name}{"\n"}{end}' 2>/dev/null | grep -E 'ceph[-.]rbd' | head -n1 || echo "ocs-storagecluster-ceph-rbd")

oc get project "$PROJECT" &>/dev/null || oc new-project "$PROJECT"
oc project "$PROJECT"

PY_IMG=$(oc get is python -n openshift -o jsonpath='{range .status.tags[*]}{.tag}{" "}{.items[0].dockerImageReference}{"\n"}{end}' 2>/dev/null \
	  | awk '$1 ~ /^3\./ && $2 != "" {print $1, $2}' | sort -V | tail -n1 | awk '{print $2}')

if [[ -z "$PY_IMG" ]]; then
	    PY_IMG=$(oc get is python -n openshift -o jsonpath='{range .status.tags[*]}{.tag}{" "}{.items[0].dockerImageReference}{"\n"}{end}' 2>/dev/null \
		          | awk '$1 == "latest" && $2 != "" {print $2; exit}')
fi

if [[ -z "$PY_IMG" ]]; then
	    echo "[ERROR] No Python 3 ImageStream found in namespace 'openshift'."
	        exit 1
fi
echo "[INFO] Selected Python 3 base image: $PY_IMG"

rm -rf "$BUILD_DIR" && mkdir -p "$BUILD_DIR"
cd "$BUILD_DIR"

cat <<'EOF' > app.py
import html
import json
import os
import socket
import sys
import time
from http.server import BaseHTTPRequestHandler, HTTPServer
from socketserver import ThreadingMixIn

DATA_DIR = "/data"
STATE_FILE = os.path.join(DATA_DIR, "dashy.json")


class ThreadedHTTPServer(ThreadingMixIn, HTTPServer):
    daemon_threads = True


def is_data_mounted():
    try:
        with open("/proc/mounts", "r", encoding="utf-8") as f:
            for line in f:
                parts = line.split()
                if len(parts) >= 2 and parts[1] == DATA_DIR:
                    return True
    except Exception:
        return False
    return False


def init_storage():
    if not is_data_mounted():
        print("FATAL: /data is not mounted as a PersistentVolume. Attach PVC 'dashy-pvc' at /data.", file=sys.stderr, flush=True)
        sys.exit(1)
    try:
        probe = os.path.join(DATA_DIR, ".write_check")
        with open(probe, "w", encoding="utf-8") as f:
            f.write("ok\n")
        os.remove(probe)
        if not os.path.exists(STATE_FILE):
            with open(STATE_FILE, "w", encoding="utf-8") as f:
                json.dump({"status": "healthy", "initialized_at": time.strftime("%Y-%m-%d %H:%M:%S UTC", time.gmtime())}, f, indent=2)
    except Exception as e:
        print("FATAL: /data is mounted but not writable: " + str(e), file=sys.stderr, flush=True)
        sys.exit(1)


class Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        if self.path == "/favicon.ico":
            self.send_response(204)
            self.send_header("Connection", "close")
            self.end_headers()
            return
        try:
            with open(STATE_FILE, "r", encoding="utf-8") as f:
                state = json.load(f)
        except Exception:
            state = {"status": "healthy", "initialized_at": "unknown"}

        body = (
            "<!doctype html><html><head><meta charset='utf-8'><title>Dashy</title></head>"
            "<body style='font-family:sans-serif;max-width:720px;margin:40px auto'>"
            "<h1>Dashy Dashboard</h1>"
            "<p style='color:green'><strong>Status:</strong> Running with persistent storage mounted at <code>/data</code></p>"
            "<p><strong>Pod:</strong> " + html.escape(socket.gethostname()) + "</p>"
            "<p><strong>Initialized:</strong> " + html.escape(state.get("initialized_at", "")) + "</p>"
            "</body></html>"
        ).encode("utf-8")

        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Cache-Control", "no-store")
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Connection", "close")
        self.end_headers()
        self.wfile.write(body)


if __name__ == "__main__":
    init_storage()
    print("Dashy listening on 0.0.0.0:8080 with /data mounted", flush=True)
    ThreadedHTTPServer(("0.0.0.0", 8080), Handler).serve_forever()
EOF

cat <<EOF > Dockerfile
FROM ${PY_IMG}
USER 0
RUN mkdir -p /opt/app
COPY app.py /opt/app/app.py
RUN chmod -R a+rX /opt/app && \
    python3 -m py_compile /opt/app/app.py && \
    python3 -c "import html, json, os, socket, sys, time, socketserver, http.server; print('Build self-test OK')"
USER 1001
EXPOSE 8080
CMD ["python3", "-u", "/opt/app/app.py"]
EOF

oc get bc "$BUILD_NAME" -n "$PROJECT" &>/dev/null || \
	    oc new-build --name="$BUILD_NAME" --binary --strategy=docker -n "$PROJECT"
oc start-build "$BUILD_NAME" --from-dir="$BUILD_DIR" --follow -n "$PROJECT"

oc get deployment "$APP_NAME" -n "$PROJECT" &>/dev/null || \
	    oc new-app --name="$APP_NAME" --image-stream="${PROJECT}/${BUILD_NAME}:latest" -n "$PROJECT"

oc get route "$APP_NAME" -n "$PROJECT" &>/dev/null || \
	    oc expose service "$APP_NAME" --hostname="dashy.${APPS_DOMAIN}" -n "$PROJECT"

sleep 8
oc get pods,route -n "$PROJECT"

echo ""
echo "================================================================="
echo " [OK] Q6 lab scenario is ready (dashy is crashing without /data)."
echo " URL: http://dashy.${APPS_DOMAIN}"
echo " Detected Ceph RBD StorageClass: ${RBD_SC}"
echo " Your troubleshooting steps:"
echo "   1. oc project dashy && oc get pods"
echo "   2. oc logs -l deployment=dashy -n dashy"
echo "   3. oc set volume deploy/dashy --add --type=pvc --name=dashy-pvc \\"
echo "        --claim-size=1Gi --claim-name=dashy-pvc \\"
echo "        --claim-class=${RBD_SC} --mount-path=/data -n dashy"
echo "   4. Verify http://dashy.${APPS_DOMAIN} in Firefox, then run ./grade_q6.sh"
echo "================================================================="

