#!/usr/bin/env bash
set -euo pipefail

echo "=================================================="
echo "   Setting up EX370 Question 12 Exam Environment"
echo "=================================================="

# 1. Create /home/opsadm directory and sample files/folders
sudo mkdir -p /home/opsadm/mumbojumbo/sub1 /home/opsadm/mumbojumbo/sub2
sudo chown -R student:student /home/opsadm

echo "Artifact 1 - Rosetta Stone" > /home/opsadm/file1
echo "Artifact 2 - Extra local file" > /home/opsadm/file2
echo "Artifact 3 - Review Exhibit" > /home/opsadm/file3
echo "Nested item A" > /home/opsadm/mumbojumbo/itemA.txt
echo "Nested item B" > /home/opsadm/mumbojumbo/sub1/itemB.txt
echo "Nested item C" > /home/opsadm/mumbojumbo/sub2/itemC.txt

echo "[OK] Sample files & 'mumbojumbo' tree created in /home/opsadm"

# 2. Ensure 'museum' project exists (clean if leftover)
oc new-project museum >/dev/null 2>&1 || oc project museum >/dev/null

# 3. Verify RGW StorageClass & Route exist in cluster
if oc get sc ocs-storagecluster-ceph-rgw >/dev/null 2>&1; then
  echo "[OK] StorageClass 'ocs-storagecluster-ceph-rgw' is available"
else
  echo "[WARN] StorageClass 'ocs-storagecluster-ceph-rgw' not found! Check CephObjectStore."
fi

RGW_ROUTE=$(oc get route -n openshift-storage -o jsonpath='{range .items[*]}{.metadata.name}: {.spec.host}{"\n"}{end}' | grep -i rgw || true)
echo "[INFO] RGW Route(s) in openshift-storage:"
echo "${RGW_ROUTE:-  (check 'oc get route -n openshift-storage')}"

echo "=================================================="
echo "   Q12 Environment Ready!"
echo "=================================================="

