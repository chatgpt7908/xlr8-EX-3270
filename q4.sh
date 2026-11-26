#!/usr/bin/env bash
# DO370 Q4 Validation Script: Configure ResourceQuota 'florflok' in 'ex370-squash'

PASS_COUNT=0
FAIL_COUNT=0

pass() {
	    echo -e "[\e[32mPASS\e[0m] $1"
	        ((PASS_COUNT++))
	}

fail() {
	    echo -e "[\e[31mFAIL\e[0m] $1"
	        ((FAIL_COUNT++))
	}

echo "================================================================="
echo " Grading Q4: ResourceQuota 'florflok' in Project 'ex370-squash'"
echo "================================================================="

if ! oc whoami &>/dev/null; then
	    oc login -u admin -p redhatocp https://api.ocp4.example.com:6443 &>/dev/null || {
		            fail "Unable to authenticate to OpenShift API"
	            exit 1
		        }
fi

# 1. Check project 'ex370-squash'
if oc get project ex370-squash &>/dev/null; then
	    pass "Project 'ex370-squash' exists"
    else
	        fail "Project 'ex370-squash' does NOT exist"
		    echo "================================================================="
		        echo " Summary: $PASS_COUNT PASSED, $FAIL_COUNT FAILED"
			    echo "================================================================="
			        exit 1
fi

# 2. Check ResourceQuota 'florflok' exists
if oc get resourcequota florflok -n ex370-squash &>/dev/null; then
	    pass "ResourceQuota 'florflok' exists in 'ex370-squash'"
    else
	        fail "ResourceQuota 'florflok' does NOT exist in 'ex370-squash'"
		    echo "================================================================="
		        echo " Summary: $PASS_COUNT PASSED, $FAIL_COUNT FAILED"
			    echo "================================================================="
			        exit 1
fi

# 3. Validate hard quota fields
TOTAL_PVCS=$(oc get resourcequota florflok -n ex370-squash -o jsonpath='{.spec.hard.persistentvolumeclaims}')
TOTAL_STORAGE=$(oc get resourcequota florflok -n ex370-squash -o jsonpath='{.spec.hard.requests\.storage}')
GAIA_PVCS=$(oc get resourcequota florflok -n ex370-squash -o jsonpath='{.spec.hard.gaia\.storageclass\.storage\.k8s\.io/persistentvolumeclaims}')
GAIA_STORAGE=$(oc get resourcequota florflok -n ex370-squash -o jsonpath='{.spec.hard.gaia\.storageclass\.storage\.k8s\.io/requests\.storage}')

if [[ "$TOTAL_PVCS" == "2" ]]; then
	    pass "Total PVC limit is 2 (persistentvolumeclaims: 2)"
    else
	        fail "Total PVC limit is '${TOTAL_PVCS:-unset}' (expected: 2)"
fi

if [[ "$TOTAL_STORAGE" == "5Gi" ]]; then
	    pass "Total storage request limit is 5Gi (requests.storage: 5Gi)"
    else
	        fail "Total storage request limit is '${TOTAL_STORAGE:-unset}' (expected: 5Gi)"
fi

if [[ "$GAIA_PVCS" == "1" ]]; then
	    pass "StorageClass 'gaia' PVC limit is 1"
    else
	        fail "StorageClass 'gaia' PVC limit is '${GAIA_PVCS:-unset}' (expected: 1)"
fi

if [[ "$GAIA_STORAGE" == "1Gi" ]]; then
	    pass "StorageClass 'gaia' storage request limit is 1Gi"
    else
	        fail "StorageClass 'gaia' storage request limit is '${GAIA_STORAGE:-unset}' (expected: 1Gi)"
fi

# 4. Functional Admission Checks via server-side dry-run (no leftover PVCs)
# 4a. 1Gi PVC on 'gaia' should succeed
if oc create -f - --dry-run=server &>/dev/null <<EOF
apiVersion: v1
kind: PersistentVolumeClaim
metadata:
  name: dryrun-gaia-valid
  namespace: ex370-squash
spec:
  accessModes: [ReadWriteMany]
  storageClassName: gaia
  resources:
    requests:
      storage: 1Gi
EOF
then
	    pass "Admission test: 1Gi PVC on 'gaia' accepted"
    else
	        fail "Admission test: 1Gi PVC on 'gaia' rejected (expected acceptance)"
fi

# 4b. 2Gi PVC on 'gaia' should be rejected (> 1Gi gaia quota)
if oc create -f - --dry-run=server &>/dev/null <<EOF
apiVersion: v1
kind: PersistentVolumeClaim
metadata:
  name: dryrun-gaia-exceed
  namespace: ex370-squash
spec:
  accessModes: [ReadWriteMany]
  storageClassName: gaia
  resources:
    requests:
      storage: 2Gi
EOF
then
	    fail "Admission test: 2Gi PVC on 'gaia' accepted (expected rejection > 1Gi)"
    else
	        pass "Admission test: 2Gi PVC on 'gaia' properly rejected (> 1Gi)"
fi

# 4c. 6Gi PVC on default/rbd StorageClass should be rejected (> 5Gi total quota)
if oc create -f - --dry-run=server &>/dev/null <<EOF
apiVersion: v1
kind: PersistentVolumeClaim
metadata:
  name: dryrun-total-exceed
  namespace: ex370-squash
spec:
  accessModes: [ReadWriteOnce]
  storageClassName: ocs-storagecluster-ceph-rbd
  resources:
    requests:
      storage: 6Gi
EOF
then
	    fail "Admission test: 6Gi PVC accepted (expected rejection > 5Gi total quota)"
    else
	        pass "Admission test: 6Gi PVC properly rejected (> 5Gi total quota)"
fi

echo "================================================================="
echo " Summary: $PASS_COUNT PASSED, $FAIL_COUNT FAILED"
echo "================================================================="

[[ $FAIL_COUNT -eq 0 ]] && exit 0 || exit 1

