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
echo "   EX370 Question 12 Grading: Ceph RGW & s3cmd"
echo "=================================================="

# 1. Namespace & OBC Check
if oc get ns museum >/dev/null 2>&1; then
  pass "Namespace 'museum' exists"
else
  fail "Namespace 'museum' does NOT exist"
fi

OBC_COUNT=$(oc get obc -n museum --no-headers 2>/dev/null | wc -l | tr -d ' ')
OBC_NAME=$(oc get obc -n museum -o jsonpath='{.items[0].metadata.name}' 2>/dev/null || echo "")
OBC_SC=$(oc get obc "$OBC_NAME" -n museum -o jsonpath='{.spec.storageClassName}' 2>/dev/null || echo "")
OBC_PHASE=$(oc get obc "$OBC_NAME" -n museum -o jsonpath='{.status.phase}' 2>/dev/null || echo "")

if [[ "$OBC_COUNT" -eq 1 && "$OBC_NAME" == "ex370-archive" ]]; then
  pass "Single OBC 'ex370-archive' exists in 'museum'"
else
  fail "Expected single OBC 'ex370-archive' in 'museum' (found count=${OBC_COUNT}, name='${OBC_NAME:-missing}')"
fi

[[ "$OBC_SC" == "ocs-storagecluster-ceph-rgw" ]] \
  && pass "OBC 'ex370-archive' uses StorageClass 'ocs-storagecluster-ceph-rgw'" \
  || fail "OBC StorageClass is '${OBC_SC:-missing}' (expected: ocs-storagecluster-ceph-rgw)"

[[ "$OBC_PHASE" == "Bound" ]] \
  && pass "OBC 'ex370-archive' is Bound" \
  || fail "OBC 'ex370-archive' phase is '${OBC_PHASE:-missing}' (expected: Bound)"

# 2. s3cmd Configuration File Check (/home/opsadm/.s3cfg-archive)
CFG="/home/opsadm/.s3cfg-archive"
if [[ -f "$CFG" ]]; then
  pass "Configuration file '$CFG' exists"
  if grep -E -i "^[[:space:]]*use_https[[:space:]]*=[[:space:]]*True" "$CFG" >/dev/null; then
    pass "Configuration file enables HTTPS (use_https = True)"
  else
    fail "Configuration file does NOT have 'use_https = True'"
  fi
else
  fail "Configuration file '$CFG' does NOT exist"
fi

# 3. Bucket Accessibility, Versioning & Object Layout Check
BUCKET=$(oc get cm ex370-archive -n museum -o jsonpath='{.data.BUCKET_NAME}' 2>/dev/null || echo "")
if [[ -z "$BUCKET" && -f "$CFG" ]]; then
  BUCKET=$(s3cmd -c "$CFG" ls 2>/dev/null | awk '/ex370-archive/ {sub("s3://","",$3); print $3; exit}' || echo "")
fi

if [[ -n "$BUCKET" && -f "$CFG" ]] && s3cmd -c "$CFG" ls "s3://${BUCKET}/" >/dev/null 2>&1; then
  pass "Bucket 's3://${BUCKET}' is accessible via '$CFG'"

  INFO_OUT=$(s3cmd -c "$CFG" info "s3://${BUCKET}" 2>/dev/null || echo "")
  if echo "$INFO_OUT" | grep -E -i "Versioning:[[:space:]]*Enabled" >/dev/null; then
    pass "Object versioning is Enabled on 's3://${BUCKET}'"
  else
    fail "Object versioning is NOT Enabled on 's3://${BUCKET}'"
  fi

  if s3cmd -c "$CFG" ls "s3://${BUCKET}/file1" 2>/dev/null | grep -E "file1$" >/dev/null; then
    pass "File 'file1' is present at bucket root"
  else
    fail "File 'file1' is MISSING at bucket root"
  fi

  if s3cmd -c "$CFG" ls "s3://${BUCKET}/review/file3" 2>/dev/null | grep -E "review/file3$" >/dev/null; then
    pass "File 'file3' is present under prefix 'review/'"
  else
    fail "File 'file3' is MISSING under prefix 'review/'"
  fi

  TREE_COUNT=$(s3cmd -c "$CFG" ls -r "s3://${BUCKET}/mumbojumbo/" 2>/dev/null | wc -l | tr -d ' ')
  if [[ "$TREE_COUNT" -ge 3 ]]; then
    pass "Directory tree 'mumbojumbo/' is present at bucket root (${TREE_COUNT} objects)"
  else
    fail "Directory tree 'mumbojumbo/' is missing or incomplete at bucket root (found ${TREE_COUNT} objects)"
  fi
else
  fail "Cannot access bucket 's3://${BUCKET:-unknown}' using '$CFG'"
fi

echo "=================================================="
echo "   Q12 RESULT: ${PASS} PASSED | ${FAIL} FAILED"
echo "=================================================="
exit "$FAIL"

