i#!/usr/bin/env bash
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
echo "   EX370 Question 11 Grading: OADP Restore"
echo "=================================================="

# 1. Dependency Check: Q10 Backup 'backup-quotes' must be Completed
BK_PHASE=$(oc get backup backup-quotes -n openshift-adp -o jsonpath='{.status.phase}' 2>/dev/null || echo "")
if [[ "$BK_PHASE" == "Completed" ]]; then
  pass "Prerequisite Q10 Backup 'backup-quotes' is Completed"
else
  fail "Prerequisite Q10 Backup 'backup-quotes' phase is '${BK_PHASE:-missing}' (expected: Completed)"
fi

# 2. Restore Resource 'recuperare' Check
if oc get restore recuperare -n openshift-adp >/dev/null 2>&1; then
  pass "Restore 'recuperare' exists in 'openshift-adp'"
else
  fail "Restore 'recuperare' NOT found in 'openshift-adp'"
fi

REST_BK=$(oc get restore recuperare -n openshift-adp -o jsonpath='{.spec.backupName}' 2>/dev/null || echo "")
REST_PV=$(oc get restore recuperare -n openshift-adp -o jsonpath='{.spec.restorePVs}' 2>/dev/null || echo "")
REST_MAP=$(oc get restore recuperare -n openshift-adp -o jsonpath='{.spec.namespaceMapping.quotes}' 2>/dev/null || echo "")
REST_PHASE=$(oc get restore recuperare -n openshift-adp -o jsonpath='{.status.phase}' 2>/dev/null || echo "")

[[ "$REST_BK" == "backup-quotes" ]] \
  && pass "Restore 'recuperare' uses backupName 'backup-quotes'" \
  || fail "Restore 'recuperare' backupName is '${REST_BK:-missing}' (expected: backup-quotes)"

[[ "$REST_PV" == "true" ]] \
  && pass "Restore 'recuperare' has restorePVs set to 'true'" \
  || fail "Restore 'recuperare' restorePVs is '${REST_PV:-false}' (expected: true)"

[[ "$REST_MAP" == "restituo" ]] \
  && pass "Restore 'recuperare' maps namespace 'quotes' -> 'restituo'" \
  || fail "Restore 'recuperare' namespaceMapping for 'quotes' is '${REST_MAP:-missing}' (expected: restituo)"

[[ "$REST_PHASE" == "Completed" ]] \
  && pass "Restore 'recuperare' phase is 'Completed'" \
  || fail "Restore 'recuperare' phase is '${REST_PHASE:-missing}' (expected: Completed)"

# 3. Restored Application & Storage in 'restituo'
if oc get ns restituo >/dev/null 2>&1; then
  pass "Target namespace 'restituo' exists"
else
  fail "Target namespace 'restituo' does NOT exist"
fi

REST_PVC_PHASE=$(oc get pvc data -n restituo -o jsonpath='{.status.phase}' 2>/dev/null || echo "")
REST_PVC_SC=$(oc get pvc data -n restituo -o jsonpath='{.spec.storageClassName}' 2>/dev/null || echo "")

[[ "$REST_PVC_PHASE" == "Bound" ]] \
  && pass "Restored PVC 'data' in 'restituo' is Bound" \
  || fail "Restored PVC 'data' phase is '${REST_PVC_PHASE:-missing}' (expected: Bound)"

[[ "$REST_PVC_SC" == "ocs-storagecluster-cephfs" ]] \
  && pass "Restored PVC 'data' uses StorageClass 'ocs-storagecluster-cephfs'" \
  || fail "Restored PVC 'data' StorageClass is '${REST_PVC_SC:-missing}' (expected: ocs-storagecluster-cephfs)"

REST_READY=$(oc get deploy startrek -n restituo -o jsonpath='{.status.readyReplicas}' 2>/dev/null || echo "0")
if [[ "${REST_READY:-0}" -ge 1 ]]; then
  pass "Restored Deployment 'startrek' in 'restituo' has ${REST_READY} ready replica(s)"
else
  fail "Restored Deployment 'startrek' in 'restituo' is NOT ready"
fi

REST_POD=$(oc get pod -n restituo -l app=startrek -o jsonpath='{.items[0].metadata.name}' 2>/dev/null || echo "")
if [[ -n "$REST_POD" ]] && oc exec -n restituo "$REST_POD" -- ls -A /mnt/data 2>/dev/null | grep -E "." >/dev/null; then
  pass "Restored Pod '${REST_POD}' contains persisted data in '/mnt/data'"
else
  fail "Restored Pod '${REST_POD:-missing}' is missing data in '/mnt/data'"
fi

# 4. Functional Parity Check (Route output in 'restituo' matches 'quotes')
ORIG_ROUTE=$(oc get route -n quotes -o jsonpath='{.items[0].spec.host}' 2>/dev/null || echo "")
REST_ROUTE=$(oc get route -n restituo -o jsonpath='{.items[0].spec.host}' 2>/dev/null || echo "")

ORIG_OUT=$(curl -sk --max-time 5 "http://${ORIG_ROUTE}/quotes.txt" 2>/dev/null || echo "")
REST_OUT=$(curl -sk --max-time 5 "http://${REST_ROUTE}/quotes.txt" 2>/dev/null || echo "")

if [[ -n "$REST_ROUTE" && -n "$REST_OUT" ]]; then
  pass "Restored Route 'http://${REST_ROUTE}' is serving application data"
else
  fail "Restored Route 'http://${REST_ROUTE:-missing}' did NOT return expected output"
fi

if [[ -n "$ORIG_OUT" && "$ORIG_OUT" == "$REST_OUT" ]]; then
  pass "Restored app output in 'restituo' matches original 'quotes' app identically"
else
  fail "Restored app output does NOT match original 'quotes' app"
fi

echo "=================================================="
echo "   Q11 RESULT: ${PASS} PASSED | ${FAIL} FAILED"
echo "=================================================="
exit "$FAIL"

