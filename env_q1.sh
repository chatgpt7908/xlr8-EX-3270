#!/usr/bin/env bash
# DO370 Q1 Validation Script (Emulates Red Hat `lab grade`)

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
echo " Grading Q1: Deploying OpenShift Data Foundation (Internal Mode)"
echo "================================================================="

# 0. Verify cluster authentication
if ! oc whoami &>/dev/null; then
	    echo "Not logged in. Attempting login as admin..."
	        oc login -u admin -p redhatocp https://api.ocp4.example.com:6443 &>/dev/null || {
			        fail "Unable to authenticate to OpenShift API"
		        exit 1
			    }
fi

# Detect worker nodes dynamically (handles worker01-03 in DO370 lab or worker0-3 in exam prompt)
WORKERS=($(oc get nodes -l node-role.kubernetes.io/worker -o jsonpath='{.items[*].metadata.name}'))
EXPECTED_NODE_COUNT=${#WORKERS[@]}

if [[ $EXPECTED_NODE_COUNT -lt 3 ]]; then
	    fail "Expected at least 3 worker nodes, found $EXPECTED_NODE_COUNT"
    else
	        pass "Detected $EXPECTED_NODE_COUNT worker nodes: ${WORKERS[*]}"
fi

# 1. Check openshift-local-storage namespace & Local Storage Operator
if oc get ns openshift-local-storage &>/dev/null; then
	    pass "Namespace 'openshift-local-storage' exists"
    else
	        fail "Namespace 'openshift-local-storage' is missing"
fi

LSO_PHASE=$(oc get csv -n openshift-local-storage -o jsonpath='{.items[?(@.spec.displayName=="Local Storage")].status.phase}' 2>/dev/null)
if [[ "$LSO_PHASE" == "Succeeded" ]]; then
	    pass "Local Storage Operator CSV status is Succeeded"
    else
	        fail "Local Storage Operator CSV status is '${LSO_PHASE:-Not Found}' (expected: Succeeded)"
fi

# 2. Check openshift-storage namespace & monitoring label
if oc get ns openshift-storage &>/dev/null; then
	    pass "Namespace 'openshift-storage' exists"
    else
	        fail "Namespace 'openshift-storage' is missing"
fi

MON_LABEL=$(oc get ns openshift-storage -o jsonpath='{.metadata.labels.openshift\.io/cluster-monitoring}' 2>/dev/null)
if [[ "$MON_LABEL" == "true" ]]; then
	    pass "Namespace 'openshift-storage' has label openshift.io/cluster-monitoring=true"
    else
	        fail "Namespace 'openshift-storage' missing label openshift.io/cluster-monitoring=true (found: '${MON_LABEL:-none}')"
fi

# 3. Check ODF Operator & Console Plugin
ODF_PHASE=$(oc get csv -n openshift-storage -o jsonpath='{.items[?(@.spec.displayName=="OpenShift Data Foundation")].status.phase}' 2>/dev/null)
if [[ "$ODF_PHASE" == "Succeeded" ]]; then
	    pass "OpenShift Data Foundation Operator CSV status is Succeeded"
    else
	        fail "OpenShift Data Foundation Operator CSV status is '${ODF_PHASE:-Not Found}' (expected: Succeeded)"
fi

CONSOLE_PLUGIN=$(oc get console.operator cluster -o jsonpath='{.spec.plugins}' 2>/dev/null)
if [[ "$CONSOLE_PLUGIN" == *"odf-console"* ]]; then
	    pass "ODF Console plugin ('odf-console') is enabled"
    else
	        fail "ODF Console plugin ('odf-console') is NOT enabled in console.operator"
fi

# 4. Check LocalVolumeDiscovery & Disk Detection across worker nodes
LVDR_COUNT=$(oc get localvolumediscoveryresults -n openshift-local-storage --no-headers 2>/dev/null | wc -l)
if [[ "$LVDR_COUNT" -ge "$EXPECTED_NODE_COUNT" ]]; then
	    pass "LocalVolumeDiscovery detected disks on all $LVDR_COUNT worker nodes"
    else
	        fail "LocalVolumeDiscovery found results for $LVDR_COUNT nodes (expected: $EXPECTED_NODE_COUNT)"
fi

# 5. Check LocalVolumeSet configuration (1 unpartitioned disk per worker, Block mode)
LVS_NAME=$(oc get localvolumeset -n openshift-local-storage -o jsonpath='{.items[0].metadata.name}' 2>/dev/null)
if [[ -n "$LVS_NAME" ]]; then
	    MAX_DEV=$(oc get localvolumeset "$LVS_NAME" -n openshift-local-storage -o jsonpath='{.spec.maxDeviceCount}')
	        PROV_COUNT=$(oc get localvolumeset "$LVS_NAME" -n openshift-local-storage -o jsonpath='{.status.totalProvisionedDeviceCount}')
		    VOL_MODE=$(oc get localvolumeset "$LVS_NAME" -n openshift-local-storage -o jsonpath='{.spec.volumeMode}')
		        LVS_SC=$(oc get localvolumeset "$LVS_NAME" -n openshift-local-storage -o jsonpath='{.spec.storageClassName}')

			    if [[ "$MAX_DEV" == "1" ]]; then
				            pass "LocalVolumeSet '$LVS_NAME' enforces maxDeviceCount=1 per node"
					        else
							        fail "LocalVolumeSet '$LVS_NAME' maxDeviceCount is '${MAX_DEV:-unset}' (expected: 1)"
								    fi

								        if [[ "$PROV_COUNT" == "$EXPECTED_NODE_COUNT" ]]; then
										        pass "Provisioned $PROV_COUNT Local PVs (1 per worker node) via StorageClass '$LVS_SC'"
											    else
												            fail "Provisioned $PROV_COUNT Local PVs (expected: $EXPECTED_NODE_COUNT)"
													        fi

														    if [[ "$VOL_MODE" == "Block" ]]; then
															            pass "LocalVolumeSet volumeMode is 'Block'"
																        else
																		        fail "LocalVolumeSet volumeMode is '$VOL_MODE' (expected: Block)"
																			    fi
																		    else
																			        fail "No LocalVolumeSet resource found in 'openshift-local-storage'"
fi

# Verify bound PVs point to unpartitioned whole disks (e.g., /dev/sdb, /dev/vdb, not /dev/sdb1)
PART_FOUND=0
for pv in $(oc get pv -o jsonpath='{.items[?(@.spec.storageClassName=="'"$LVS_SC"'")].metadata.name}' 2>/dev/null); do
	    DEV_PATH=$(oc get pv "$pv" -o jsonpath='{.spec.local.path}')
	        # Resolve symlink/device name check for trailing partition digits on sdX/vdX/nvmeXnYpZ
		    if [[ "$DEV_PATH" =~ (sd[a-z]+|vd[a-z]+)[0-9]+$ ]] || [[ "$DEV_PATH" =~ nvme[0-9]+n[0-9]+p[0-9]+$ ]]; then
			            fail "PV '$pv' uses a partitioned device ($DEV_PATH) instead of a raw disk"
				            PART_FOUND=1
					        fi
					done
					if [[ $PART_FOUND -eq 0 && -n "$LVS_NAME" ]]; then
						    pass "All local PVs use unpartitioned raw block devices"
					fi

					# 6. Check ODF Storage Labels on Worker Nodes
					LABELED_NODES=$(oc get nodes -l cluster.ocs.openshift.io/openshift-storage="" --no-headers 2>/dev/null | wc -l)
					if [[ "$LABELED_NODES" -eq "$EXPECTED_NODE_COUNT" ]]; then
						    pass "All $LABELED_NODES worker nodes have label cluster.ocs.openshift.io/openshift-storage=''"
					    else
						        fail "Found $LABELED_NODES nodes with ODF storage label (expected: $EXPECTED_NODE_COUNT)"
					fi

					# 7. Check StorageCluster, CephCluster, and NooBaa Health
					SC_PHASE=$(oc get storagecluster -n openshift-storage -o jsonpath='{.items[0].status.phase}' 2>/dev/null)
					if [[ "$SC_PHASE" == "Ready" ]]; then
						    pass "StorageCluster phase is 'Ready'"
					    else
						        fail "StorageCluster phase is '${SC_PHASE:-Not Found}' (expected: Ready)"
					fi

					CEPH_HEALTH=$(oc get cephcluster -n openshift-storage -o jsonpath='{.items[0].status.ceph.health}' 2>/dev/null)
					if [[ "$CEPH_HEALTH" == "HEALTH_OK" ]]; then
						    pass "CephCluster health is 'HEALTH_OK' (Data Resiliency green)"
					    else
						        fail "CephCluster health is '${CEPH_HEALTH:-Not Found}' (expected: HEALTH_OK)"
					fi

					NOOBAA_PHASE=$(oc get noobaa -n openshift-storage -o jsonpath='{.items[0].status.phase}' 2>/dev/null)
					if [[ "$NOOBAA_PHASE" == "Ready" ]]; then
						    pass "NooBaa (MCG) phase is 'Ready'"
					    else
						        fail "NooBaa (MCG) phase is '${NOOBAA_PHASE:-Not Found}' (expected: Ready)"
					fi

					# 8. Check Default ODF StorageClasses
					EXPECTED_SCS=("ocs-storagecluster-ceph-rbd" "ocs-storagecluster-cephfs" "ocs-storagecluster-ceph-rgw" "openshift-storage.noobaa.io")
					for sc in "${EXPECTED_SCS[@]}"; do
						    if oc get sc "$sc" &>/dev/null; then
							            pass "StorageClass '$sc' is present"
								        else
										        fail "StorageClass '$sc' is missing"
											    fi
										    done

										    # 9. Check for any failing/crashing pods in openshift-storage
										    BAD_PODS=$(oc get pods -n openshift-storage --no-headers 2>/dev/null | grep -Ev 'Running|Completed' | wc -l)
										    if [[ "$BAD_PODS" -eq 0 ]]; then
											        pass "All pods in 'openshift-storage' are Running or Completed"
											else
												    fail "$BAD_PODS pod(s) in 'openshift-storage' are not Running/Completed"
										    fi

										    echo "================================================================="
										    echo " Summary: $PASS_COUNT PASSED, $FAIL_COUNT FAILED"
										    echo "================================================================="

										    [[ $FAIL_COUNT -eq 0 ]] && exit 0 || exit 1

