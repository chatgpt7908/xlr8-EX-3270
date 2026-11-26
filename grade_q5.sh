#!/usr/bin/env bash
# Q5 Grading Script: Validates 'amoeba', PVC 'xenon' (500Mi, gaia), /app/data mount, route, web UI, and restart persistence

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
echo " Grading Q5: File-Based Storage (Project: amoeba, App: wind)"
echo "================================================================="

if ! oc whoami &>/dev/null; then
	    oc login -u admin -p redhatocp https://api.ocp4.example.com:6443 &>/dev/null || {
		            fail "Unable to authenticate to OpenShift API"
	            exit 1
		        }
fi

if oc get project amoeba &>/dev/null; then
	    pass "Project 'amoeba' exists"
    else
	        fail "Project 'amoeba' does NOT exist"
		    echo "================================================================="
		        echo " Summary: $PASS_COUNT PASSED, $FAIL_COUNT FAILED"
			    echo "================================================================="
			        exit 1
fi

if oc get pvc xenon -n amoeba &>/dev/null; then
	    PVC_SC=$(oc get pvc xenon -n amoeba -o jsonpath='{.spec.storageClassName}')
	        PVC_SIZE=$(oc get pvc xenon -n amoeba -o jsonpath='{.spec.resources.requests.storage}')
		    PVC_PHASE=$(oc get pvc xenon -n amoeba -o jsonpath='{.status.phase}')

		        [[ "$PVC_SC" == "gaia" ]] && pass "PVC 'xenon' uses StorageClass 'gaia'" || fail "PVC 'xenon' StorageClass is '${PVC_SC:-unset}' (expected: gaia)"
			    [[ "$PVC_SIZE" == "500Mi" ]] && pass "PVC 'xenon' size is 500Mi" || fail "PVC 'xenon' size is '${PVC_SIZE:-unset}' (expected: 500Mi)"
			        [[ "$PVC_PHASE" == "Bound" ]] && pass "PVC 'xenon' is Bound" || fail "PVC 'xenon' status is '${PVC_PHASE:-Pending}' (expected: Bound)"
			else
				    fail "PVC 'xenon' does NOT exist in 'amoeba'"
fi

if oc get deployment wind -n amoeba &>/dev/null; then
	    MOUNT_OK=$(oc get deployment wind -n amoeba -o jsonpath='{.spec.template.spec.containers[0].volumeMounts[?(@.mountPath=="/app/data")].mountPath}')
	        READY_PODS=$(oc get deployment wind -n amoeba -o jsonpath='{.status.readyReplicas}')

		    [[ "$MOUNT_OK" == "/app/data" ]] && pass "Deployment 'wind' mounts volume at '/app/data'" || fail "Deployment 'wind' missing '/app/data' mount"
		        [[ "${READY_PODS:-0}" -ge 1 ]] && pass "Deployment 'wind' has $READY_PODS ready pod(s)" || fail "Deployment 'wind' has 0 ready pods"
		else
			    fail "Deployment 'wind' does NOT exist in 'amoeba'"
fi

ROUTE_HOST=$(oc get route wind -n amoeba -o jsonpath='{.spec.host}' 2>/dev/null || true)
if [[ "$ROUTE_HOST" == "wind.apps.ocp4.example.com" || "$ROUTE_HOST" == "win.apps.ocp4.example.com" ]]; then
	    pass "Route 'wind' host is '$ROUTE_HOST'"
    else
	        fail "Route 'wind' host is '${ROUTE_HOST:-missing}' (expected: wind.apps.ocp4.example.com)"
fi

if [[ -n "$ROUTE_HOST" ]]; then
	    HTTP_CODE=$(curl -s -o /tmp/q5_grade_body.html -w "%{http_code}" "http://$ROUTE_HOST" 2>/dev/null || echo "000")
	        if [[ "$HTTP_CODE" == "200" ]] && grep -q "<title>EDITOR</title>" /tmp/q5_grade_body.html 2>/dev/null; then
			        pass "Interactive EDITOR web UI is reachable at http://$ROUTE_HOST (HTTP 200)"
				    else
					            fail "Web endpoint http://$ROUTE_HOST returned HTTP $HTTP_CODE or missing EDITOR page"
						        fi
							    rm -f /tmp/q5_grade_body.html
fi

POD_BEFORE=$(oc get pods -n amoeba -l deployment=wind --field-selector=status.phase=Running -o jsonpath='{.items[0].metadata.name}' 2>/dev/null || true)
if [[ -n "$POD_BEFORE" ]]; then
	    PROBE_VAL="q5-persist-$(date +%s)"
	        if oc exec -n amoeba "$POD_BEFORE" -- sh -c "echo '$PROBE_VAL' > /app/data/.grade_probe" 2>/dev/null; then
			        pass "Wrote persistence probe into /app/data inside pod '$POD_BEFORE'"
				        oc delete pod "$POD_BEFORE" -n amoeba --wait=true --timeout=60s &>/dev/null || true
					        oc rollout status deployment/wind -n amoeba --timeout=90s &>/dev/null || true
						        POD_AFTER=$(oc get pods -n amoeba -l deployment=wind --field-selector=status.phase=Running -o jsonpath='{.items[0].metadata.name}' 2>/dev/null || true)
							        PERSISTED=$(oc exec -n amoeba "$POD_AFTER" -- cat /app/data/.grade_probe 2>/dev/null || true)
								        oc exec -n amoeba "$POD_AFTER" -- rm -f /app/data/.grade_probe 2>/dev/null || true

									        if [[ -n "$POD_AFTER" && "$POD_AFTER" != "$POD_BEFORE" && "$PERSISTED" == "$PROBE_VAL" ]]; then
											            pass "Data persisted across pod restart ($POD_BEFORE -> $POD_AFTER)"
												            else
														                fail "Data did NOT persist across pod restart"
																        fi
																	    else
																		            fail "Could not write to /app/data inside pod '$POD_BEFORE'"
																			        fi
																			else
																				    fail "No running 'wind' pod found to test persistence"
fi

echo "================================================================="
echo " Summary: $PASS_COUNT PASSED, $FAIL_COUNT FAILED"
echo "================================================================="

[[ $FAIL_COUNT -eq 0 ]] && exit 0 || exit 1

