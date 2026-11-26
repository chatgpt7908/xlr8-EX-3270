#!/usr/bin/env bash
# Q5 Creation Script: Builds the interactive Python 3 EDITOR image (amoeba/wind-snippet:latest)

set -euo pipefail

PROJECT="amoeba"
BUILD_NAME="wind-snippet"
BUILD_DIR="$HOME/q5-app"

cd "$HOME"

if ! oc whoami &>/dev/null; then
	    oc login -u admin -p redhatocp https://api.ocp4.example.com:6443
fi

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
from http.server import BaseHTTPRequestHandler, HTTPServer
from socketserver import ThreadingMixIn
from urllib.parse import parse_qs

DATA_DIR = "/app/data"
DATA_FILE = os.path.join(DATA_DIR, "snippets.json")


class ThreadedHTTPServer(ThreadingMixIn, HTTPServer):
    daemon_threads = True


def load_items():
    if not os.path.exists(DATA_FILE):
        return []
    try:
        with open(DATA_FILE, "r", encoding="utf-8") as f:
            return json.load(f)
    except Exception:
        return []


def save_items(items):
    os.makedirs(DATA_DIR, exist_ok=True)
    with open(DATA_FILE, "w", encoding="utf-8") as f:
        json.dump(items, f, indent=2)


def render_page(items, err=""):
    cards = ""
    for item in reversed(items):
        t = html.escape(item.get("title", ""))
        l = html.escape(item.get("language", ""))
        c = html.escape(item.get("code", ""))
        cards += (
            "<div style='border:1px solid #ccc;padding:12px;margin:10px 0;border-radius:6px'>"
            "<strong>Title:</strong> " + t + " | <strong>Language:</strong> " + l +
            "<pre style='background:#f4f4f4;padding:10px;margin-top:8px'>" + c + "</pre></div>"
        )
    if not cards:
        cards = "<p><i>No snippets saved in /app/data/snippets.json yet.</i></p>"

    err_html = "<p style='color:red'><b>Error:</b> " + html.escape(err) + "</p>" if err else ""

    return (
        "<!doctype html><html><head><meta charset='utf-8'><title>EDITOR</title></head>"
        "<body style='font-family:sans-serif;max-width:760px;margin:30px auto'>"
        "<h1>EDITOR</h1>" + err_html +
        "<form method='POST' action='/'>"
        "<p>Title:<br><input name='title' required style='width:100%;padding:6px'></p>"
        "<p>Language:<br><input name='language' value='shell' required style='width:100%;padding:6px'></p>"
        "<p>Snippet code:<br><textarea name='code' rows='4' required style='width:100%;padding:6px'></textarea></p>"
        "<button type='submit' style='padding:8px 16px'>Save Snippet</button>"
        "</form><hr><h2>Saved Snippets (/app/data/snippets.json)</h2>" + cards +
        "</body></html>"
    )


class Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        if self.path == "/favicon.ico":
            self.send_response(204)
            self.send_header("Connection", "close")
            self.end_headers()
            return
        body = render_page(load_items()).encode("utf-8")
        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Cache-Control", "no-store")
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Connection", "close")
        self.end_headers()
        self.wfile.write(body)

    def do_POST(self):
        length = int(self.headers.get("Content-Length", "0"))
        raw = self.rfile.read(length).decode("utf-8")
        fields = {k: v[0] for k, v in parse_qs(raw).items()}
        items = load_items()
        items.append({
            "title": fields.get("title", ""),
            "language": fields.get("language", ""),
            "code": fields.get("code", ""),
        })
        try:
            save_items(items)
        except Exception as e:
            body = render_page(load_items(), str(e)).encode("utf-8")
            self.send_response(500)
            self.send_header("Content-Type", "text/html; charset=utf-8")
            self.send_header("Content-Length", str(len(body)))
            self.send_header("Connection", "close")
            self.end_headers()
            self.wfile.write(body)
            return
        self.send_response(303)
        self.send_header("Location", "/")
        self.send_header("Connection", "close")
        self.end_headers()


if __name__ == "__main__":
    os.makedirs(DATA_DIR, exist_ok=True)
    print("EDITOR listening on 0.0.0.0:8080", flush=True)
    ThreadedHTTPServer(("0.0.0.0", 8080), Handler).serve_forever()
EOF

cat <<EOF > Dockerfile
FROM ${PY_IMG}
USER 0
RUN mkdir -p /opt/app /app/data
COPY app.py /opt/app/app.py
RUN chmod -R a+rX /opt/app && chmod -R 777 /app/data && \
    python3 -m py_compile /opt/app/app.py && \
    python3 -c "import html, json, os, socketserver, http.server, urllib.parse; print('Build self-test OK')"
USER 1001
EXPOSE 8080
CMD ["python3", "-u", "/opt/app/app.py"]
EOF

oc get bc "$BUILD_NAME" -n "$PROJECT" &>/dev/null || \
	    oc new-build --name="$BUILD_NAME" --binary --strategy=docker -n "$PROJECT"
oc start-build "$BUILD_NAME" --from-dir="$BUILD_DIR" --follow -n "$PROJECT"

echo ""
echo "================================================================="
echo " [OK] Verified image ready: ${PROJECT}/${BUILD_NAME}:latest"
echo " Next manual exam steps:"
echo "   1. oc new-app --name=wind --image-stream=${PROJECT}/${BUILD_NAME}:latest -n ${PROJECT}"
echo "   2. oc expose service wind --hostname=wind.apps.ocp4.example.com -n ${PROJECT}"
echo "   3. Open http://wind.apps.ocp4.example.com in Firefox & test pod restart"
echo "   4. oc set volume deployment/wind --add --type=pvc --name=xenon --claim-name=xenon --claim-size=500Mi --claim-class=gaia --mount-path=/app/data -n ${PROJECT}"
echo "================================================================="

