#!/usr/bin/env bash
# Q9 Destroy Script: Cleanly removes Logging/Loki CRs, Operators, OBC, BlockPool, StorageClass, and s3cmd config

set -u

LOG_NS="openshift-logging"
LOKI_OP_NS="openshift-operators-redhat"
ODF_NS="openshift-storage"

cd "$HOME"

echo "================================================================="
echo " Destroying Q9 Resources (Logging, Loki, OBC, BlockPool, s3cmd)"
echo "================================================================="

if ! oc whoami &>/dev/null; then
    oc login -u admin -p redhatocp https://api.ocp4.example.com:6443 &>/dev/null || {
        echo "[ERROR] Not logged in to OpenShift cluster."
        exit 1
    }
fi

# 1. Delete Logging & Loki Custom Resources first (prevents stuck finalizers)
echo "[INFO] Deleting ClusterLogForwarder, ClusterLogging, and LokiStack..."
oc delete clusterlogforwarder instance -n "$LOG_NS" --wait=false 2>/dev/null || true
oc delete clusterlogging instance -n "$LOG_NS" --wait=false 2>/dev/null || true
oc delete lokistack logging-loki -n "$LOG_NS" --wait=false 2>/dev/null || true
sleep 5

for cr in "clusterlogforwarder/instance" "clusterlogging/instance" "lokistack/logging-loki"; do
    if oc get "$cr" -n "$LOG_NS" &>/dev/null; then
        oc patch "$cr" -n "$LOG_NS" -p '{"metadata":{"finalizers":null}}' --type=merge 2>/dev/null || true
        oc delete "$cr" -n "$LOG_NS" --wait=false 2>/dev/null || true
    fi
done

# 2. Delete OBC, Secret, and PVCs in openshift-logging
echo "[INFO] Deleting OBC 'loki-bucket-odf', Secret 'logging-loki-odf', and PVCs..."
oc delete secret logging-loki-odf -n "$LOG_NS" --ignore-not-found 2>/dev/null || true

if oc get obc loki-bucket-odf -n "$LOG_NS" &>/dev/null; then
    oc delete obc loki-bucket-odf -n "$LOG_NS" --wait=false 2>/dev/null || true
    sleep 3
    oc patch obc loki-bucket-odf -n "$LOG_NS" -p '{"metadata":{"finalizers":null}}' --type=merge 2>/dev/null || true
fi

for pvc in $(oc get pvc -n "$LOG_NS" -o jsonpath='{.items[*].metadata.name}' 2>/dev/null || true); do
    oc patch pvc "$pvc" -n "$LOG_NS" -p '{"metadata":{"finalizers":null}}' --type=merge 2>/dev/null || true
    oc delete pvc "$pvc" -n "$LOG_NS" --wait=false 2>/dev/null || true
done

# 3. Delete StorageClass and CephBlockPool
echo "[INFO] Deleting StorageClass 'loki-temporary-storage' and CephBlockPool 'loki-block-pool'..."
oc delete sc loki-temporary-storage --ignore-not-found 2>/dev/null || true
if oc get cephblockpool loki-block-pool -n "$ODF_NS" &>/dev/null; then
    oc delete cephblockpool loki-block-pool -n "$ODF_NS" --wait=false 2>/dev/null || true
    sleep 3
    if oc get cephblockpool loki-block-pool -n "$ODF_NS" &>/dev/null; then
        oc patch cephblockpool loki-block-pool -n "$ODF_NS" -p '{"metadata":{"finalizers":null}}' --type=merge 2>/dev/null || true
    fi
fi

# 4. Uninstall OpenShift Logging Operator & Loki Operator
echo "[INFO] Removing OpenShift Logging and Loki Operator Subscriptions & CSVs..."
for sub in $(oc get subscription -n "$LOG_NS" -o name 2>/dev/null | grep -i logging || true); do
    oc delete "$sub" -n "$LOG_NS" --ignore-not-found 2>/dev/null || true
done
for csv in $(oc get csv -n "$LOG_NS" -o name 2>/dev/null | grep -i logging || true); do
    oc delete "$csv" -n "$LOG_NS" --ignore-not-found 2>/dev/null || true
done

for sub in $(oc get subscription -n "$LOKI_OP_NS" -o name 2>/dev/null | grep -i loki || true); do
    oc delete "$sub" -n "$LOKI_OP_NS" --ignore-not-found 2>/dev/null || true
done
for csv in $(oc get csv -n "$LOKI_OP_NS" -o name 2>/dev/null | grep -i loki || true); do
    oc delete "$csv" -n "$LOKI_OP_NS" --ignore-not-found 2>/dev/null || true
done

# 5. Delete openshift-logging namespace (with stuck-namespace finalizer fallback)
if oc get project "$LOG_NS" &>/dev/null; then
    echo "[INFO] Deleting namespace '$LOG_NS'..."
    oc delete project "$LOG_NS" --wait=false 2>/dev/null || true
    sleep 5
    if oc get project "$LOG_NS" &>/dev/null; then
        for r in $(oc api-resources --verbs=list,patch --namespaced -o name 2>/dev/null || true); do
            for obj in $(oc get "$r" -n "$LOG_NS" -o name 2>/dev/null || true); do
                oc patch "$obj" -n "$LOG_NS" -p '{"metadata":{"finalizers":null}}' --type=merge 2>/dev/null || true
            done
        done
        oc get namespace "$LOG_NS" -o json 2>/dev/null \
            | python3 -c 'import sys, json; d=json.load(sys.stdin); d["spec"]["finalizers"]=[]; print(json.dumps(d))' \
            | oc replace --raw "/api/v1/namespaces/$LOG_NS/finalize" -f - &>/dev/null || true
    fi
fi

# 6. Clean up any leftover PVs from openshift-logging
for pv in $(oc get pv -o jsonpath='{range .items[?(@.spec.claimRef.namespace=="'"$LOG_NS"'")]}{.metadata.name}{" "}{end}' 2>/dev/null || true); do
    oc patch pv "$pv" -p '{"spec":{"claimRef":null},"metadata":{"finalizers":null}}' --type=merge 2>/dev/null || true
    oc delete pv "$pv" --wait=false 2>/dev/null || true
    echo "[OK] Leftover PV '$pv' removed."
done

# 7. Clean up /root/.s3cfg and /root/lifecycle.xml
echo "[INFO] Removing /root/.s3cfg and /root/lifecycle.xml..."
sudo rm -f /root/.s3cfg /root/lifecycle.xml 2>/dev/null || true

oc project default &>/dev/null || true

echo "================================================================="
echo " Q9 Destroy complete."
echo "================================================================="

