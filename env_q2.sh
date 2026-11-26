#!/usr/bin/env bash
# DO370 Q2 Validation Script: Configure Resource Management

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
echo " Grading Q2: Configure Resource Management (Project: wenzentu)"
echo "================================================================="

if ! oc whoami &>/dev/null; then
	    oc login -u admin -p redhatocp https://api.ocp4.example.com:6443 &>/dev/null || {
		            fail "Unable to authenticate to OpenShift API"
	            exit 1
		        }
fi

# 1. Verify project 'wenzentu' exists
if oc get project wenzentu &>/dev/null; then
	    pass "Project 'wenzentu' exists"
    else
	        fail "Project 'wenzentu' does NOT exist"
		    echo "================================================================="
		        echo " Summary: $PASS_COUNT PASSED, $FAIL_COUNT FAILED"
			    echo "================================================================="
			        exit 1
fi

# 2. Verify user 'john' permissions (read-only view, no create/update/delete)
if [[ "$(oc auth can-i get pods --as=john -n wenzentu 2>/dev/null)" == "yes" ]] && \
	   [[ "$(oc auth can-i list services --as=john -n wenzentu 2>/dev/null)" == "yes" ]] && \
	      [[ "$(oc auth can-i get deployments --as=john -n wenzentu 2>/dev/null)" == "yes" ]]; then
    pass "User 'john' can list/get resources in 'wenzentu' (oc get all)"
else
	    fail "User 'john' cannot view all standard resources in 'wenzentu'"
fi

JOHN_WRITE_OK=1
for action in "create pods" "patch services" "delete deployments" "create pvc"; do
	    RES=$(oc auth can-i $action --as=john -n wenzentu 2>/dev/null)
	        if [[ "$RES" != "no" ]]; then
			        fail "User 'john' is allowed to '$action' in 'wenzentu' (expected: no)"
				        JOHN_WRITE_OK=0
					    fi
				    done
				    if [[ $JOHN_WRITE_OK -eq 1 ]]; then
					        pass "User 'john' cannot create, modify, or delete resources in 'wenzentu'"
				    fi

				    # 3. Verify user 'bob' permissions (can create ServiceAccount, cannot escalate privileges)
				    if [[ "$(oc auth can-i create serviceaccounts --as=bob -n wenzentu 2>/dev/null)" == "yes" ]]; then
					        pass "User 'bob' can create ServiceAccounts in 'wenzentu'"
					else
						    fail "User 'bob' CANNOT create ServiceAccounts in 'wenzentu'"
				    fi

				    BOB_ESCALATE_OK=1
				    for action in "create rolebindings" "update rolebindings" "patch rolebindings" "create roles" "escalate roles" "bind roles" "create clusterrolebindings"; do
					        RES=$(oc auth can-i $action --as=bob -n wenzentu 2>/dev/null)
						    if [[ "$RES" != "no" ]]; then
							            fail "Privilege escalation risk: 'bob' can '$action' in 'wenzentu' (expected: no)"
								            BOB_ESCALATE_OK=0
									        fi
									done
									if [[ $BOB_ESCALATE_OK -eq 1 ]]; then
										    pass "User 'bob' cannot elevate privileges or modify RBAC in 'wenzentu'"
									fi

									# 4. Verify LimitRange exists and enforces PVC min=1Gi and max=9Gi
									LR_COUNT=$(oc get limitrange -n wenzentu --no-headers 2>/dev/null | wc -l)
									if [[ "$LR_COUNT" -ge 1 ]]; then
										    pass "LimitRange object found in 'wenzentu'"
									    else
										        fail "No LimitRange object found in 'wenzentu'"
									fi

									# Check spec values directly across any LimitRange in wenzentu
									PVC_MIN=$(oc get limitrange -n wenzentu -o jsonpath='{.items[*].spec.limits[?(@.type=="PersistentVolumeClaim")].min.storage}' 2>/dev/null)
									PVC_MAX=$(oc get limitrange -n wenzentu -o jsonpath='{.items[*].spec.limits[?(@.type=="PersistentVolumeClaim")].max.storage}' 2>/dev/null)

									if [[ "$PVC_MIN" == "1Gi" ]]; then
										    pass "LimitRange sets PersistentVolumeClaim min storage = 1Gi"
									    else
										        fail "LimitRange PersistentVolumeClaim min storage is '${PVC_MIN:-unset}' (expected: 1Gi)"
									fi

									if [[ "$PVC_MAX" == "9Gi" ]]; then
										    pass "LimitRange sets PersistentVolumeClaim max storage = 9Gi"
									    else
										        fail "LimitRange PersistentVolumeClaim max storage is '${PVC_MAX:-unset}' (expected: 9Gi)"
									fi

									# 5. Functional Admission Test via server-side dry-run (no leftover resources)
									# Test 500Mi (should be rejected)
									if oc create -f - --dry-run=server &>/dev/null <<EOF
apiVersion: v1
kind: PersistentVolumeClaim
metadata:
  name: dryrun-small-pvc
  namespace: wenzentu
spec:
  accessModes: [ReadWriteOnce]
  resources:
    requests:
      storage: 500Mi
EOF
then
	    fail "Admission test: 500Mi PVC was accepted (expected rejection < 1Gi)"
    else
	        pass "Admission test: 500Mi PVC properly rejected (< 1Gi)"
									fi

									# Test 5Gi (should be accepted)
									if oc create -f - --dry-run=server &>/dev/null <<EOF
apiVersion: v1
kind: PersistentVolumeClaim
metadata:
  name: dryrun-valid-pvc
  namespace: wenzentu
spec:
  accessModes: [ReadWriteOnce]
  resources:
    requests:
      storage: 5Gi
EOF
then
	    pass "Admission test: 5Gi PVC accepted (within 1Gi–9Gi)"
    else
	        fail "Admission test: 5Gi PVC was rejected (expected acceptance within 1Gi–9Gi)"
									fi

									# Test 10Gi (should be rejected)
									if oc create -f - --dry-run=server &>/dev/null <<EOF
apiVersion: v1
kind: PersistentVolumeClaim
metadata:
  name: dryrun-large-pvc
  namespace: wenzentu
spec:
  accessModes: [ReadWriteOnce]
  resources:
    requests:
      storage: 10Gi
EOF
then
	    fail "Admission test: 10Gi PVC was accepted (expected rejection > 9Gi)"
    else
	        pass "Admission test: 10Gi PVC properly rejected (> 9Gi)"
									fi

									echo "================================================================="
									echo " Summary: $PASS_COUNT PASSED, $FAIL_COUNT FAILED"
									echo "================================================================="

									[[ $FAIL_COUNT -eq 0 ]] && exit 0 || exit 1

