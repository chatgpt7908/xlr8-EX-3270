#!/usr/bin/env bash
set -uo pipefail

PASS=0
FAIL=0

pass() {
  echo -e "\e[32m[PASS]\e[0m $1"
  PASS=$((PASS + 1))
}

fail() {
  echo -e "\e[31m[FAIL]\e[0m $1"
  FAIL=$((FAIL + 1))
}

echo "=================================================="
echo "   EX370 Question 10 Grading: OADP Backup"
echo "=================================================="

# 1. Application Storage & Data in 'quotes'
PVC_PHASE=$(oc get pvc data -n quotes -o jsonpath='{.status.phase}' 2>/dev/null || echo "")
PVC_SC=$(oc get pvc data -n quotes -o jsonpath='{.spec.storageClassName}' 2>/dev/null || echo "")
PVC_SIZE=$(oc get pvc data -n quotes -o jsonpath='{.spec.resources.requests.storage}' 2>/dev/null || echo "")

[[ "$PVC_PHASE" == "Bound" ]] \
  && pass "PVC 'data' in 'quotes' is Bound" \
  || fail "PVC 'data' phase is '${PVC_PHASE:-missing}' (expected: Bound)"

[[ "$PVC_SC" == "ocs-storagecluster-cephfs" ]] \
  && pass "PVC 'data' uses StorageClass 'ocs-storagecluster-cephfs'" \
  || fail "PVC 'data' StorageClass is '${PVC_SC:-missing}' (expected: ocs-storagecluster-cephfs)"

[[ "$PVC_SIZE" == "150Mi" ]] \
  && pass "PVC 'data' requested size is '150Mi'" \
  || fail "PVC 'data' size is '${PVC_SIZE:-missing}' (expected: 150Mi)"

MOUNT_PATH=$(oc get deploy startrek -n quotes -o jsonpath='{.spec.template.spec.containers[0].volumeMounts[*].mountPath}' 2>/dev/null || echo "")
if echo "$MOUNT_PATH" | grep -E "/mnt/data" >/dev/null; then
  pass "Deployment 'startrek' mounts PVC at '/mnt/data'"
else
  fail "Deployment 'startrek' does NOT mount PVC at '/mnt/data' (found: '${MOUNT_PATH:-none}')"
fi

POD=$(oc get pod -n quotes -l app=startrek -o jsonpath='{.items[0].metadata.name}' 2>/dev/null || echo "")
if [[ -n "$POD" ]] && oc exec -n quotes "$POD" -- ls -A /mnt/data 2>/dev/null | grep -E "." >/dev/null; then
  pass "Pod '${POD}' contains copied data in '/mnt/data'"
else
  fail "Directory '/mnt/data' in pod '${POD:-missing}' is empty or pod not running"
fi

ROUTE_HOST=$(oc get route -n quotes -o jsonpath='{.items[0].spec.host}' 2>/dev/null || echo "")
if [[ -n "$ROUTE_HOST" ]] && curl -sk --max-time 5 "http://${ROUTE_HOST}/quotes.txt" 2>/dev/null | grep -E "." >/dev/null; then
  pass "Route 'http://${ROUTE_HOST}' is serving application data"
else
  fail "Route 'http://${ROUTE_HOST:-missing}' did NOT return expected output"
fi

# 2. OADP Operator Check
OADP_CSV=$(oc get csv -n openshift-adp -o jsonpath='{range .items[*]}{.metadata.name}:{.status.phase}{"\n"}{end}' 2>/dev/null || echo "")
if echo "$OADP_CSV" | grep -E "oadp-operator.*:Succeeded" >/dev/null; then
  pass "OADP Operator is installed and Succeeded in 'openshift-adp'"
else
  fail "OADP Operator is NOT Succeeded in 'openshift-adp'"
fi

# 3. OBC & Cloud Credentials Check (any valid OBC/secret name referenced by DPA)
OBC_NAME=$(oc get obc -n openshift-adp -o jsonpath='{.items[0].metadata.name}' 2>/dev/null || echo "")
OBC_SC=$(oc get obc "$OBC_NAME" -n openshift-adp -o jsonpath='{.spec.storageClassName}' 2>/dev/null || echo "")
OBC_PHASE=$(oc get obc "$OBC_NAME" -n openshift-adp -o jsonpath='{.status.phase}' 2>/dev/null || echo "")

if [[ -n "$OBC_NAME" && "$OBC_SC" == "openshift-storage.noobaa.io" ]]; then
  pass "OBC '${OBC_NAME}' uses StorageClass 'openshift-storage.noobaa.io'"
else
  fail "OBC StorageClass is '${OBC_SC:-missing}' (expected: openshift-storage.noobaa.io)"
fi

if [[ "$OBC_PHASE" == "Bound" ]]; then
  pass "OBC '${OBC_NAME}' is Bound"
else
  fail "OBC '${OBC_NAME:-missing}' phase is '${OBC_PHASE:-missing}' (expected: Bound)"
fi

DPA_NAME=$(oc get dpa -n openshift-adp -o jsonpath='{.items[0].metadata.name}' 2>/dev/null || echo "")
CRED_SECRET=$(oc get dpa "$DPA_NAME" -n openshift-adp -o jsonpath='{.spec.backupLocations[0].velero.credential.name}' 2>/dev/null || echo "cloud-credentials")

if [[ -n "$CRED_SECRET" ]] && oc get secret "$CRED_SECRET" -n openshift-adp -o jsonpath='{.data.cloud}' 2>/dev/null | grep -E "." >/dev/null; then
  pass "Secret '${CRED_SECRET}' exists in 'openshift-adp' with 'cloud' key"
else
  fail "Secret '${CRED_SECRET:-cloud-credentials}' missing or empty in 'openshift-adp'"
fi

# 4. DataProtectionApplication, BSL & VolumeSnapshotClass Labels
if [[ -n "$DPA_NAME" ]]; then
  pass "DataProtectionApplication '${DPA_NAME}' exists in 'openshift-adp'"
else
  fail "No DataProtectionApplication found in 'openshift-adp'"
fi

BSL_PHASE=$(oc get backupstoragelocation -n openshift-adp -o jsonpath='{.items[0].status.phase}' 2>/dev/null || echo "")
BSL_NAME=$(oc get backupstoragelocation -n openshift-adp -o jsonpath='{.items[0].metadata.name}' 2>/dev/null || echo "")
if [[ "$BSL_PHASE" == "Available" ]]; then
  pass "BackupStorageLocation '${BSL_NAME}' is Available"
else
  fail "BackupStorageLocation '${BSL_NAME:-missing}' phase is '${BSL_PHASE:-Unknown}' (expected: Available)"
fi

UNLABELED_VSC=$(oc get volumesnapshotclass -o jsonpath='{range .items[*]}{.metadata.name}:{.metadata.labels.velero\.io/csi-volumesnapshot-class}{"\n"}{end}' 2>/dev/null | grep -E -v ":true$" || echo "")
if [[ -z "$UNLABELED_VSC" ]]; then
  pass "All VolumeSnapshotClasses have label 'velero.io/csi-volumesnapshot-class=true'"
else
  fail "Some VolumeSnapshotClasses lack label 'velero.io/csi-volumesnapshot-class=true'"
fi

# 5. Backup Resource Check
BK_NS=$(oc get backup backup-quotes -n openshift-adp -o jsonpath='{.spec.includedNamespaces[*]}' 2>/dev/null || echo "")
BK_TTL=$(oc get backup backup-quotes -n openshift-adp -o jsonpath='{.spec.ttl}' 2>/dev/null || echo "")
BK_PHASE=$(oc get backup backup-quotes -n openshift-adp -o jsonpath='{.status.phase}' 2>/dev/null || echo "")

if echo "$BK_NS" | grep -E "(^| )quotes( |$)" >/dev/null; then
  pass "Backup 'backup-quotes' includes namespace 'quotes'"
else
  fail "Backup 'backup-quotes' includedNamespaces is '${BK_NS:-missing}' (expected: quotes)"
fi

if [[ "$BK_TTL" == "1080h" || "$BK_TTL" == "1080h0m0s" ]]; then
  pass "Backup 'backup-quotes' TTL is 45 days (${BK_TTL})"
else
  fail "Backup 'backup-quotes' TTL is '${BK_TTL:-missing}' (expected: 1080h)"
fi

if [[ "$BK_PHASE" == "Completed" ]]; then
  pass "Backup 'backup-quotes' phase is 'Completed'"
else
  fail "Backup 'backup-quotes' phase is '${BK_PHASE:-missing}' (expected: Completed)"
fi

echo "=================================================="
echo "   Q10 RESULT: ${PASS} PASSED | ${FAIL} FAILED"
echo "=================================================="
exit "$FAIL"

