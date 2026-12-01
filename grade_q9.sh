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

echo "=============================================="
echo "   EX370 Question 9 Grading: OpenShift Logging"
echo "=============================================="

# 1. Operators Check
LOKI_CSV=$(oc get csv -n openshift-operators-redhat -o jsonpath='{range .items[*]}{.metadata.name}:{.status.phase}{"\n"}{end}' 2>/dev/null || echo "")
if echo "$LOKI_CSV" | grep -E "loki-operator.*:Succeeded" >/dev/null; then
  pass "Loki Operator is installed and Succeeded"
else
  fail "Loki Operator is NOT Succeeded in 'openshift-operators-redhat'"
fi

LOG_CSV=$(oc get csv -n openshift-logging -o jsonpath='{range .items[*]}{.metadata.name}:{.status.phase}{"\n"}{end}' 2>/dev/null || echo "")
if echo "$LOG_CSV" | grep -E "cluster-logging.*:Succeeded" >/dev/null; then
  pass "OpenShift Logging Operator is installed and Succeeded"
else
  fail "OpenShift Logging Operator is NOT Succeeded in 'openshift-logging'"
fi

# 2. OBC Check (Any valid OBC name in openshift-logging using NooBaa SC)
OBC_NAME=$(oc get obc -n openshift-logging -o jsonpath='{.items[0].metadata.name}' 2>/dev/null || echo "")
OBC_SC=$(oc get obc "$OBC_NAME" -n openshift-logging -o jsonpath='{.spec.storageClassName}' 2>/dev/null || echo "")
OBC_PHASE=$(oc get obc "$OBC_NAME" -n openshift-logging -o jsonpath='{.status.phase}' 2>/dev/null || echo "")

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

# 3. Dynamic S3 Secret Check (reads whatever secret name LokiStack references)
SECRET_NAME=$(oc get lokistack logging-loki -n openshift-logging -o jsonpath='{.spec.storage.secret.name}' 2>/dev/null || echo "")

if [[ -n "$SECRET_NAME" ]] && oc get secret "$SECRET_NAME" -n openshift-logging >/dev/null 2>&1; then
  KEYS=$(oc get secret "$SECRET_NAME" -n openshift-logging -o jsonpath='{.data}' 2>/dev/null || echo "")
  if [[ "$KEYS" == *"access_key_id"* && "$KEYS" == *"access_key_secret"* && "$KEYS" == *"bucketnames"* && "$KEYS" == *"endpoint"* ]]; then
    pass "Secret '${SECRET_NAME}' exists in 'openshift-logging' with required S3 keys"
  else
    fail "Secret '${SECRET_NAME}' is missing required keys (access_key_id, access_key_secret, bucketnames, endpoint)"
  fi
else
  fail "Referenced Loki S3 Secret '${SECRET_NAME:-missing}' NOT found in 'openshift-logging'"
fi

# 4. CephBlockPool & StorageClass Check
POOL_PHASE=$(oc get cephblockpool loki-block-pool -n openshift-storage -o jsonpath='{.status.phase}' 2>/dev/null || echo "")
if [[ "$POOL_PHASE" == "Ready" ]]; then
  pass "CephBlockPool 'loki-block-pool' exists and is Ready"
else
  fail "CephBlockPool 'loki-block-pool' phase is '${POOL_PHASE:-missing}' (expected: Ready)"
fi

SC_PROV=$(oc get sc loki-temporary-storage -o jsonpath='{.provisioner}' 2>/dev/null || echo "")
SC_POOL=$(oc get sc loki-temporary-storage -o jsonpath='{.parameters.pool}' 2>/dev/null || echo "")
SC_RECLAIM=$(oc get sc loki-temporary-storage -o jsonpath='{.reclaimPolicy}' 2>/dev/null || echo "")
SC_BIND=$(oc get sc loki-temporary-storage -o jsonpath='{.volumeBindingMode}' 2>/dev/null || echo "")

[[ "$SC_PROV" == "openshift-storage.rbd.csi.ceph.com" ]] \
  && pass "StorageClass 'loki-temporary-storage' provisioner is 'openshift-storage.rbd.csi.ceph.com'" \
  || fail "StorageClass provisioner is '${SC_PROV:-missing}' (expected: openshift-storage.rbd.csi.ceph.com)"

[[ "$SC_POOL" == "loki-block-pool" ]] \
  && pass "StorageClass 'loki-temporary-storage' uses pool 'loki-block-pool'" \
  || fail "StorageClass pool is '${SC_POOL:-missing}' (expected: loki-block-pool)"

[[ "$SC_RECLAIM" == "Delete" ]] \
  && pass "StorageClass 'loki-temporary-storage' reclaimPolicy is 'Delete'" \
  || fail "StorageClass reclaimPolicy is '${SC_RECLAIM:-missing}' (expected: Delete)"

[[ "$SC_BIND" == "Immediate" ]] \
  && pass "StorageClass 'loki-temporary-storage' volumeBindingMode is 'Immediate'" \
  || fail "StorageClass volumeBindingMode is '${SC_BIND:-missing}' (expected: Immediate)"

# 5. LokiStack Check (checks spec or status credentialMode)
LOKI_SIZE=$(oc get lokistack logging-loki -n openshift-logging -o jsonpath='{.spec.size}' 2>/dev/null || echo "")
LOKI_SC=$(oc get lokistack logging-loki -n openshift-logging -o jsonpath='{.spec.storageClassName}' 2>/dev/null || echo "")
LOKI_MODE=$(oc get lokistack logging-loki -n openshift-logging -o jsonpath='{.spec.storage.secret.credentialMode}' 2>/dev/null || echo "")
[[ -z "$LOKI_MODE" ]] && LOKI_MODE=$(oc get lokistack logging-loki -n openshift-logging -o jsonpath='{.status.storage.credentialMode}' 2>/dev/null || echo "")
LOKI_READY=$(oc get lokistack logging-loki -n openshift-logging -o jsonpath='{.status.conditions[?(@.type=="Ready")].status}' 2>/dev/null || echo "")

[[ "$LOKI_SIZE" == "1x.demo" ]] \
  && pass "LokiStack 'logging-loki' size is '1x.demo'" \
  || fail "LokiStack size is '${LOKI_SIZE:-missing}' (expected: 1x.demo)"

[[ "$LOKI_SC" == "loki-temporary-storage" ]] \
  && pass "LokiStack 'logging-loki' uses StorageClass 'loki-temporary-storage'" \
  || fail "LokiStack StorageClass is '${LOKI_SC:-missing}' (expected: loki-temporary-storage)"

[[ "$LOKI_MODE" == "static" ]] \
  && pass "LokiStack 'logging-loki' credentialMode is 'static'" \
  || fail "LokiStack credentialMode is '${LOKI_MODE:-missing}' (expected: static)"

if [[ "$LOKI_READY" == "True" ]]; then
  pass "LokiStack 'logging-loki' is Ready"
else
  fail "LokiStack 'logging-loki' is NOT Ready yet (Ready=${LOKI_READY:-Unknown})"
fi

# 6. ClusterLogging Check
CL_MGMT=$(oc get clusterlogging instance -n openshift-logging -o jsonpath='{.spec.managementState}' 2>/dev/null || echo "")
CL_LOKI=$(oc get clusterlogging instance -n openshift-logging -o jsonpath='{.spec.logStore.lokistack.name}' 2>/dev/null || echo "")
CL_COLL=$(oc get clusterlogging instance -n openshift-logging -o jsonpath='{.spec.collection.type}' 2>/dev/null || echo "")
CL_VIS=$(oc get clusterlogging instance -n openshift-logging -o jsonpath='{.spec.visualization.type}' 2>/dev/null || echo "")

[[ "$CL_MGMT" == "Managed" ]] \
  && pass "ClusterLogging 'instance' managementState is 'Managed'" \
  || fail "ClusterLogging managementState is '${CL_MGMT:-missing}' (expected: Managed)"

[[ "$CL_LOKI" == "logging-loki" ]] \
  && pass "ClusterLogging 'instance' uses LokiStack 'logging-loki'" \
  || fail "ClusterLogging logStore LokiStack is '${CL_LOKI:-missing}' (expected: logging-loki)"

[[ "$CL_COLL" == "vector" ]] \
  && pass "ClusterLogging 'instance' collection type is 'vector'" \
  || fail "ClusterLogging collection type is '${CL_COLL:-missing}' (expected: vector)"

[[ "$CL_VIS" == "ocp-console" ]] \
  && pass "ClusterLogging 'instance' visualization type is 'ocp-console'" \
  || fail "ClusterLogging visualization type is '${CL_VIS:-missing}' (expected: ocp-console)"

# 7. ClusterLogForwarder Check (any pipeline name accepted)
CLF_IN=$(oc get clusterlogforwarder instance -n openshift-logging -o jsonpath='{.spec.pipelines[*].inputRefs[*]}' 2>/dev/null || echo "")
CLF_OUT=$(oc get clusterlogforwarder instance -n openshift-logging -o jsonpath='{.spec.pipelines[*].outputRefs[*]}' 2>/dev/null || echo "")

if echo "$CLF_IN" | grep -E "(^| )application( |$)" >/dev/null && echo "$CLF_OUT" | grep -E "(^| )default( |$)" >/dev/null; then
  pass "ClusterLogForwarder 'instance' forwards 'application' logs to 'default'"
else
  fail "ClusterLogForwarder 'instance' does NOT forward 'application' logs to 'default'"
fi

# 8. s3cmd Config & 7-Day Lifecycle Policy Check (supports ~/.s3cfg or /root/.s3cfg)
S3CFG_PATH=""
if [[ -f "$HOME/.s3cfg" ]]; then
  S3CFG_PATH="$HOME/.s3cfg"
  pass "File '$HOME/.s3cfg' exists"
elif sudo test -f /root/.s3cfg 2>/dev/null; then
  S3CFG_PATH="/root/.s3cfg"
  pass "File '/root/.s3cfg' exists"
else
  fail "Neither '$HOME/.s3cfg' nor '/root/.s3cfg' exists"
fi

if [[ -n "$S3CFG_PATH" && -n "$OBC_NAME" ]]; then
  BUCKET_NAME=$(oc get cm "$OBC_NAME" -n openshift-logging -o jsonpath='{.data.BUCKET_NAME}' 2>/dev/null || echo "")
  LIFECYCLE=$(s3cmd -c "$S3CFG_PATH" getlifecycle "s3://${BUCKET_NAME}" 2>/dev/null || sudo s3cmd -c "$S3CFG_PATH" getlifecycle "s3://${BUCKET_NAME}" 2>/dev/null || echo "")
  if echo "$LIFECYCLE" | grep -E "<Status>Enabled</Status>" >/dev/null && echo "$LIFECYCLE" | grep -E "<Days>7</Days>" >/dev/null; then
    pass "S3 bucket '${BUCKET_NAME}' has 7-day lifecycle expiration enabled"
  else
    fail "S3 bucket '${BUCKET_NAME}' does NOT have 7-day lifecycle policy enabled"
  fi
fi

echo "=============================================="
echo "   RESULT: ${PASS} PASSED | ${FAIL} FAILED"
echo "=============================================="
exit "$FAIL"

