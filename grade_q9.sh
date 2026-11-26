#!/usr/bin/env bash
# Q9 Grading Script: Validates OBC, StorageClass/BlockPool, LokiStack, ClusterLogging, ClusterLogForwarder, s3cmd, and 7-day lifecycle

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
echo " Grading Q9: Configure Logging (LokiStack + ODF + s3cmd)"
echo "================================================================="

if ! oc whoami &>/dev/null; then
	    oc login -u admin -p redhatocp https://api.ocp4.example.com:6443 &>/dev/null || {
		            fail "Unable to authenticate to OpenShift API"
	            exit 1
		        }
fi

# 1. ObjectBucketClaim: loki-bucket-odf
if oc get obc loki-bucket-odf -n openshift-logging &>/dev/null; then
	    OBC_SC=$(oc get obc loki-bucket-odf -n openshift-logging -o jsonpath='{.spec.storageClassName}')
	        OBC_PHASE=$(oc get obc loki-bucket-odf -n openshift-logging -o jsonpath='{.status.phase}')
		    [[ "$OBC_SC" == "openshift-storage.noobaa.io" ]] && pass "OBC 'loki-bucket-odf' uses StorageClass 'openshift-storage.noobaa.io'" || fail "OBC StorageClass is '${OBC_SC:-unset}' (expected: openshift-storage.noobaa.io)"
		        [[ "$OBC_PHASE" == "Bound" ]] && pass "OBC 'loki-bucket-odf' is Bound" || fail "OBC 'loki-bucket-odf' status is '${OBC_PHASE:-unknown}' (expected: Bound)"
		else
			    fail "OBC 'loki-bucket-odf' does NOT exist in 'openshift-logging'"
fi

# 2. Secret: logging-loki-odf
if oc get secret logging-loki-odf -n openshift-logging &>/dev/null; then
	    MISSING_KEYS=""
	        for key in access_key_id access_key_secret bucketnames endpoint; do
			        VAL=$(oc get secret logging-loki-odf -n openshift-logging -o jsonpath="{.data.${key}}" 2>/dev/null || true)
				        [[ -z "$VAL" ]] && MISSING_KEYS+="$key "
					    done
					        if [[ -z "$MISSING_KEYS" ]]; then
							        pass "Secret 'logging-loki-odf' contains all required S3 keys"
								    else
									            fail "Secret 'logging-loki-odf' is missing keys: $MISSING_KEYS"
										        fi
										else
											    fail "Secret 'logging-loki-odf' does NOT exist in 'openshift-logging'"
fi

# 3. CephBlockPool: loki-block-pool & StorageClass: loki-temporary-storage
if oc get cephblockpool loki-block-pool -n openshift-storage &>/dev/null; then
	    POOL_PHASE=$(oc get cephblockpool loki-block-pool -n openshift-storage -o jsonpath='{.status.phase}' 2>/dev/null || true)
	        [[ "$POOL_PHASE" == "Ready" ]] && pass "CephBlockPool 'loki-block-pool' exists and is Ready" || fail "CephBlockPool 'loki-block-pool' phase is '${POOL_PHASE:-unknown}' (expected: Ready)"
	else
		    fail "CephBlockPool 'loki-block-pool' does NOT exist in 'openshift-storage'"
fi

if oc get sc loki-temporary-storage &>/dev/null; then
	    SC_PROV=$(oc get sc loki-temporary-storage -o jsonpath='{.provisioner}')
	        SC_POOL=$(oc get sc loki-temporary-storage -o jsonpath='{.parameters.pool}')
		    SC_RECLAIM=$(oc get sc loki-temporary-storage -o jsonpath='{.reclaimPolicy}')
		        SC_BIND=$(oc get sc loki-temporary-storage -o jsonpath='{.volumeBindingMode}')

			    [[ "$SC_PROV" == "openshift-storage.rbd.csi.ceph.com" ]] && pass "StorageClass 'loki-temporary-storage' provisioner is 'openshift-storage.rbd.csi.ceph.com'" || fail "SC provisioner is '${SC_PROV:-unset}'"
			        [[ "$SC_POOL" == "loki-block-pool" ]] && pass "StorageClass 'loki-temporary-storage' uses pool 'loki-block-pool'" || fail "SC pool is '${SC_POOL:-unset}' (expected: loki-block-pool)"
				    [[ "$SC_RECLAIM" == "Delete" ]] && pass "StorageClass 'loki-temporary-storage' reclaimPolicy is 'Delete'" || fail "SC reclaimPolicy is '${SC_RECLAIM:-unset}' (expected: Delete)"
				        [[ "$SC_BIND" == "Immediate" ]] && pass "StorageClass 'loki-temporary-storage' volumeBindingMode is 'Immediate'" || fail "SC volumeBindingMode is '${SC_BIND:-unset}' (expected: Immediate)"
				else
					    fail "StorageClass 'loki-temporary-storage' does NOT exist"
fi

# 4. LokiStack: logging-loki
if oc get lokistack logging-loki -n openshift-logging &>/dev/null; then
	    LS_SIZE=$(oc get lokistack logging-loki -n openshift-logging -o jsonpath='{.spec.size}')
	        LS_SC=$(oc get lokistack logging-loki -n openshift-logging -o jsonpath='{.spec.storageClassName}')
		    LS_SEC=$(oc get lokistack logging-loki -n openshift-logging -o jsonpath='{.spec.storage.secret.name}')
		        LS_READY=$(oc get lokistack logging-loki -n openshift-logging -o jsonpath='{.status.conditions[?(@.type=="Ready")].status}')

			    [[ "$LS_SIZE" == "1x.demo" ]] && pass "LokiStack 'logging-loki' size is '1x.demo'" || fail "LokiStack size is '${LS_SIZE:-unset}' (expected: 1x.demo)"
			        [[ "$LS_SC" == "loki-temporary-storage" ]] && pass "LokiStack 'logging-loki' uses StorageClass 'loki-temporary-storage'" || fail "LokiStack StorageClass is '${LS_SC:-unset}' (expected: loki-temporary-storage)"
				    [[ "$LS_SEC" == "logging-loki-odf" ]] && pass "LokiStack 'logging-loki' uses secret 'logging-loki-odf'" || fail "LokiStack secret is '${LS_SEC:-unset}' (expected: logging-loki-odf)"
				        [[ "$LS_READY" == "True" ]] && pass "LokiStack 'logging-loki' Ready condition is True" || fail "LokiStack 'logging-loki' is not Ready yet (status: '${LS_READY:-Pending}')"
				else
					    fail "LokiStack 'logging-loki' does NOT exist in 'openshift-logging'"
fi

# 5. ClusterLogging: instance
if oc get clusterlogging instance -n openshift-logging &>/dev/null; then
	    CL_STATE=$(oc get clusterlogging instance -n openshift-logging -o jsonpath='{.spec.managementState}')
	        CL_STORE=$(oc get clusterlogging instance -n openshift-logging -o jsonpath='{.spec.logStore.type}')
		    CL_LOKI=$(oc get clusterlogging instance -n openshift-logging -o jsonpath='{.spec.logStore.lokistack.name}')
		        CL_COLL=$(oc get clusterlogging instance -n openshift-logging -o jsonpath='{.spec.collection.type}')
			    CL_VIS=$(oc get clusterlogging instance -n openshift-logging -o jsonpath='{.spec.visualization.type}')

			        [[ "$CL_STATE" == "Managed" ]] && pass "ClusterLogging 'instance' managementState is 'Managed'" || fail "ClusterLogging managementState is '${CL_STATE:-unset}'"
				    [[ "$CL_STORE" == "lokistack" && "$CL_LOKI" == "logging-loki" ]] && pass "ClusterLogging 'instance' uses LokiStack 'logging-loki'" || fail "ClusterLogging logStore is '${CL_STORE:-unset}/${CL_LOKI:-unset}'"
				        [[ "$CL_COLL" == "vector" ]] && pass "ClusterLogging 'instance' collection type is 'vector'" || fail "ClusterLogging collection type is '${CL_COLL:-unset}' (expected: vector)"
					    [[ "$CL_VIS" == "ocp-console" ]] && pass "ClusterLogging 'instance' visualization type is 'ocp-console'" || fail "ClusterLogging visualization type is '${CL_VIS:-unset}' (expected: ocp-console)"
				    else
					        fail "ClusterLogging 'instance' does NOT exist in 'openshift-logging'"
fi

# 6. ClusterLogForwarder: instance (application -> default only)
if oc get clusterlogforwarder instance -n openshift-logging &>/dev/null; then
	    CLF_CHECK=$(oc get clusterlogforwarder instance -n openshift-logging -o json | python3 -c '
	    import json, sys
	    d = json.load(sys.stdin)
	    pipes = d.get("spec", {}).get("pipelines", [])
	    app_to_default = any("application" in p.get("inputRefs", []) and "default" in p.get("outputRefs", []) for p in pipes)
	    extra_inputs = any(x in p.get("inputRefs", []) for p in pipes for x in ("audit", "infrastructure"))
	    if app_to_default and not extra_inputs:
		        print("OK")
		elif app_to_default:
			    print("EXTRA")
		    else:
			        print("BAD")
				' 2>/dev/null || echo "BAD")

				    if [[ "$CLF_CHECK" == "OK" ]]; then
					            pass "ClusterLogForwarder 'instance' forwards only 'application' logs to 'default'"
						        elif [[ "$CLF_CHECK" == "EXTRA" ]]; then
								        fail "ClusterLogForwarder 'instance' forwards 'application' to 'default' but still includes 'audit' or 'infrastructure'"
									    else
										            fail "ClusterLogForwarder 'instance' does NOT forward 'application' logs to 'default'"
											        fi
											else
												    fail "ClusterLogForwarder 'instance' does NOT exist in 'openshift-logging'"
fi

# 7. s3cmd configuration (/root/.s3cfg) & 7-day Bucket Lifecycle Policy
BUCKET_NAME=$(oc get cm loki-bucket-odf -n openshift-logging -o jsonpath='{.data.BUCKET_NAME}' 2>/dev/null || true)

if sudo test -f /root/.s3cfg; then
	    pass "File '/root/.s3cfg' exists"

	        S3_LS_OUT=$(sudo s3cmd -c /root/.s3cfg ls s3:// 2>/dev/null || sudo s3cmd -c /root/.s3cfg --no-check-certificate ls s3:// 2>/dev/null || true)
		    if [[ -n "$BUCKET_NAME" ]] && echo "$S3_LS_OUT" | grep -q "$BUCKET_NAME"; then
			            pass "s3cmd successfully lists Loki bucket '${BUCKET_NAME}'"
				        else
						        fail "s3cmd could not list bucket '${BUCKET_NAME:-unknown}' using /root/.s3cfg"
							    fi

							        if [[ -n "$BUCKET_NAME" ]]; then
									        LC_OUT=$(sudo s3cmd -c /root/.s3cfg getlifecycle "s3://${BUCKET_NAME}" 2>/dev/null || sudo s3cmd -c /root/.s3cfg --no-check-certificate getlifecycle "s3://${BUCKET_NAME}" 2>/dev/null || true)
										        if echo "$LC_OUT" | grep -q "<Status>Enabled</Status>" && echo "$LC_OUT" | grep -q "<Days>7</Days>"; then
												            pass "Bucket '${BUCKET_NAME}' lifecycle retention is Enabled and set to 7 days"
													            else
															                fail "Bucket '${BUCKET_NAME}' does NOT have an Enabled 7-day lifecycle policy"
																	        fi
																		    fi
																	    else
																		        fail "File '/root/.s3cfg' does NOT exist"
fi

echo "================================================================="
echo " Summary: $PASS_COUNT PASSED, $FAIL_COUNT FAILED"
echo "================================================================="

[[ $FAIL_COUNT -eq 0 ]] && exit 0 || exit 1

