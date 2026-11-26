#!/usr/bin/env bash
# DO370 Q3 Validation Script: Create a Custom Storage Class ('gaia')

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
echo " Grading Q3: Custom CephFS StorageClass 'gaia'"
echo "================================================================="

if ! oc whoami &>/dev/null; then
	    oc login -u admin -p redhatocp https://api.ocp4.example.com:6443 &>/dev/null || {
		            fail "Unable to authenticate to OpenShift API"
	            exit 1
		        }
fi

if oc get storageclass gaia &>/dev/null; then
	    pass "StorageClass 'gaia' exists"
    else
	        fail "StorageClass 'gaia' does NOT exist"
		    echo "================================================================="
		        echo " Summary: $PASS_COUNT PASSED, $FAIL_COUNT FAILED"
			    echo "================================================================="
			        exit 1
fi

PROV=$(oc get storageclass gaia -o jsonpath='{.provisioner}')
RECLAIM=$(oc get storageclass gaia -o jsonpath='{.reclaimPolicy}')
BIND_MODE=$(oc get storageclass gaia -o jsonpath='{.volumeBindingMode}')
EXPAND=$(oc get storageclass gaia -o jsonpath='{.allowVolumeExpansion}')

if [[ "$PROV" == "openshift-storage.cephfs.csi.ceph.com" ]]; then
	    pass "Provisioner is 'openshift-storage.cephfs.csi.ceph.com'"
    else
	        fail "Provisioner is '${PROV:-unset}' (expected: openshift-storage.cephfs.csi.ceph.com)"
fi

if [[ "$RECLAIM" == "Retain" ]]; then
	    pass "Reclaim policy is 'Retain' (data preserved on PVC deletion)"
    else
	        fail "Reclaim policy is '${RECLAIM:-unset}' (expected: Retain)"
fi

if [[ "$BIND_MODE" == "WaitForFirstConsumer" ]]; then
	    pass "Volume binding mode is 'WaitForFirstConsumer'"
    else
	        fail "Volume binding mode is '${BIND_MODE:-unset}' (expected: WaitForFirstConsumer)"
fi

if [[ "$EXPAND" == "true" ]]; then
	    pass "AllowVolumeExpansion is enabled (true)"
    else
	        fail "AllowVolumeExpansion is '${EXPAND:-false}' (expected: true)"
fi

# Dry-run PVC check referencing StorageClass 'gaia'
if oc create -f - --dry-run=server &>/dev/null <<EOF
apiVersion: v1
kind: PersistentVolumeClaim
metadata:
  name: dryrun-gaia-pvc
  namespace: default
spec:
  accessModes: [ReadWriteMany]
  storageClassName: gaia
  resources:
    requests:
      storage: 1Gi
EOF
then
	    pass "Server-side dry-run PVC referencing 'gaia' succeeded"
    else
	        fail "Server-side dry-run PVC referencing 'gaia' failed"
fi

echo "================================================================="
echo " Summary: $PASS_COUNT PASSED, $FAIL_COUNT FAILED"
echo "================================================================="

[[ $FAIL_COUNT -eq 0 ]] && exit 0 || exit 1

