#!/usr/bin/env bash
# Q6 Grading Script: Validates project 'dashy', PVC 'dashy-pvc' (Ceph RBD), /data mount, HTTP route, and persistence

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
echo " Grading Q6: Troubleshoot Application Storage (Project: dashy)"
echo "================================================================="

if ! oc whoami &>/dev/null; then
	    oc login -u admin -p redhatocp https://api.ocp4.example.com:6443 &>/dev/null || {
		            fail "Unable to authenticate to OpenShift API"
	            exit 1
		        }
fi

if oc get project dashy &>/dev/null; then
	    pass "Project 'dashy' exists"
    else
	        fail "Project 'dashy' does NOT exist"
		    echo "================================================================="
		        echo " Summary: $PASS_COUNT PASSED, $FAIL_COUNT FAILED"
			    echo "================================================================="
			        exit 1
fi

if oc get pvc dashy-pvc -n dashy &>/dev/null; then
	    PVC_SC=$(oc get pvc dashy-pvc -n dashy -o jsonpath='{.spec.storageClassName}')
	        PVC_PHASE=$(oc get pvc dashy-pvc -n dashy -o jsonpath='{.status.phase}')

		    if [[ "$PVC_SC" == *"ceph-rbd"* || "$PVC_SC" == *"ceph.rbd"* ]]; then
			            pass "PVC 'dashy-pvc' uses Ceph RBD StorageClass ('$PVC_SC')"
				        else
						        fail "PVC 'dashy-pvc' StorageClass is '${PVC_SC:-unset}' (expected Ceph RBD StorageClass)"
							    fi

							        [[ "$PVC_PHASE" == "Bound" ]] && pass "PVC 'dashy-pvc' is Bound" || fail "PVC 'dashy-pvc' status is '${PVC_PHASE:-Pending}' (expected: Bound)"
							else
								    fail "PVC 'dashy-pvc' does NOT exist in 'dashy'"
fi

if oc get deployment dashy -n dashy &>/dev/null; then
	    MOUNT_OK=$(oc get deployment dashy -n dashy -o jsonpath='{.spec.template.spec.containers[0].volumeMounts[?(@.mountPath=="/data")].mountPath}')
	        CLAIM_REF=$(oc get deployment dashy -n dashy -o jsonpath='{.spec.template.spec.volumes[*].persistentVolumeClaim.claimName}')
		    READY_PODS=$(oc get deployment dashy -n dashy -o jsonpath='{.status.readyReplicas}')

		        [[ "$MOUNT_OK" == "/data" ]] && pass "Deployment 'dashy' mounts volume at '/data'" || fail "Deployment 'dashy' missing '/data' mount"
			    [[ "$CLAIM_REF" == *"dashy-pvc"* ]] && pass "Deployment 'dashy' references PVC 'dashy-pvc'" || fail "Deployment 'dashy' does not reference PVC 'dashy-pvc'"
			        [[ "${READY_PODS:-0}" -ge 1 ]] && pass "Deployment 'dashy' has $READY_PODS ready pod(s)" || fail "Deployment 'dashy' has 0 ready pods"
			else
				    fail "Deployment 'dashy' does NOT exist in 'dashy'"
fi

ROUTE_HOST=$(oc get route dashy -n dashy -o jsonpath='{.spec.host}' 2>/dev/null || true)
if [[ -n "$ROUTE_HOST" ]]; then
	    pass "Route 'dashy' exists with host '$ROUTE_HOST'"
	        HTTP_CODE=$(curl -s -o /tmp/q6_grade_body.html -w "%{http_code}" "http://$ROUTE_HOST" 2>/dev/null || echo "000")
		    if [[ "$HTTP_CODE" == "200" ]] && grep -q "<title>Dashy</title>" /tmp/q6_grade_body.html 2>/dev/null; then
			            pass "Dashy web UI is reachable at http://$ROUTE_HOST (HTTP 200)"
				        else
						        fail "Web endpoint http://$ROUTE_HOST returned HTTP $HTTP_CODE or missing Dashy page"
							    fi
							        rm -f /tmp/q6_grade_body.html
							else
								    fail "Route 'dashy' is missing in project 'dashy'"
fi

POD_BEFORE=$(oc get pods -n dashy -l deployment=dashy --field-selector=status.phase=Running -o jsonpath='{.items[0].metadata.name}' 2>/dev/null || true)
if [[ -n "$POD_BEFORE" ]]; then
	    PROBE_VAL="q6-persist-$(date +%s)"
	        if oc exec -n dashy "$POD_BEFORE" -- sh -c "echo '$PROBE_VAL' > /data/.grade_probe" 2>/dev/null; then
			        pass "Wrote persistence probe into /data inside pod '$POD_BEFORE'"
				        oc delete pod "$POD_BEFORE" -n dashy --wait=true --timeout=60s &>/dev/null || true
					        oc rollout status deployment/dashy -n dashy --timeout=90s &>/dev/null || true
						        POD_AFTER=$(oc get pods -n dashy -l deployment=dashy --field-selector=status.phase=Running -o jsonpath='{.items[0].metadata.name}' 2>/dev/null || true)
							        PERSISTED=$(oc exec -n dashy "$POD_AFTER" -- cat /data/.grade_probe 2>/dev/null || true)
								        oc exec -n dashy "$POD_AFTER" -- rm -f /data/.grade_probe 2>/dev/null || true

									        if [[ -n "$POD_AFTER" && "$POD_AFTER" != "$POD_BEFORE" && "$PERSISTED" == "$PROBE_VAL" ]]; then
											            pass "Data persisted across pod restart ($POD_BEFORE -> $POD_AFTER)"
												            else
														                fail "Data did NOT persist across pod restart"
																        fi
																	    else
																		            fail "Could not write to /data inside pod '$POD_BEFORE'"
																			        fi
																			else
																				    fail "No running 'dashy' pod found to test persistence"
fi

echo "================================================================="
echo " Summary: $PASS_COUNT PASSED, $FAIL_COUNT FAILED"
echo "================================================================="

[[ $FAIL_COUNT -eq 0 ]] && exit 0 || exit 1

