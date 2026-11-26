#!/usr/bin/env bash
# Q5 Clean-Slate Destroy Script: Removes project 'amoeba', PVC 'xenon' (clearing finalizers), and Retained PVs

set -u

PROJECT="amoeba"
PVC_NAME="xenon"

echo "================================================================="
echo " Destroying Q5 Resources (Project: $PROJECT, PVC: $PVC_NAME)"
echo "================================================================="

if ! oc whoami &>/dev/null; then
	    oc login -u admin -p redhatocp https://api.ocp4.example.com:6443 &>/dev/null || {
		            echo "[ERROR] Not logged in to OpenShift cluster."
	            exit 1
		        }
fi

# Capture bound PV name before deleting PVC/project
PV_NAME=$(oc get pvc "$PVC_NAME" -n "$PROJECT" -o jsonpath='{.spec.volumeName}' 2>/dev/null || true)

# Delete deployment, route, service, buildconfig, imagestream first
if oc get project "$PROJECT" &>/dev/null; then
	    oc delete route,svc,deployment,bc,is --all -n "$PROJECT" --wait=false 2>/dev/null || true

	        # Explicitly remove finalizers from PVC 'xenon' and delete it
		    if oc get pvc "$PVC_NAME" -n "$PROJECT" &>/dev/null; then
			            oc patch pvc "$PVC_NAME" -n "$PROJECT" -p '{"metadata":{"finalizers":null}}' --type=merge 2>/dev/null || true
				            oc delete pvc "$PVC_NAME" -n "$PROJECT" --wait=false 2>/dev/null || true
					        fi

						    # Clear finalizers on any remaining PVCs in 'amoeba'
						        for p in $(oc get pvc -n "$PROJECT" -o jsonpath='{.items[*].metadata.name}' 2>/dev/null || true); do
								        oc patch pvc "$p" -n "$PROJECT" -p '{"metadata":{"finalizers":null}}' --type=merge 2>/dev/null || true
									        oc delete pvc "$p" -n "$PROJECT" --wait=false 2>/dev/null || true
										    done

										        # Delete project 'amoeba'
											    oc delete project "$PROJECT" --wait=false 2>/dev/null || true
											        sleep 4

												    # If project is still stuck in Terminating, clear finalizers on remaining namespaced objects & project
												        if oc get project "$PROJECT" &>/dev/null; then
														        for r in $(oc api-resources --verbs=list,patch --namespaced -o name 2>/dev/null || true); do
																            for obj in $(oc get "$r" -n "$PROJECT" -o name 2>/dev/null || true); do
																		                    oc patch "$obj" -n "$PROJECT" -p '{"metadata":{"finalizers":null}}' --type=merge 2>/dev/null || true
																				                done
																						        done
																							        oc get namespace "$PROJECT" -o json 2>/dev/null \
																									            | python3 -c 'import sys, json; d=json.load(sys.stdin); d["spec"]["finalizers"]=[]; print(json.dumps(d))' \
																										                | oc replace --raw "/api/v1/namespaces/$PROJECT/finalize" -f - &>/dev/null || true
																								    fi
																								        echo "[OK] Project '$PROJECT' and PVC '$PVC_NAME' cleanup initiated."
																								else
																									    echo "[INFO] Project '$PROJECT' already absent."
fi

# Delete Retained PV associated with amoeba/xenon
if [[ -n "$PV_NAME" ]] && oc get pv "$PV_NAME" &>/dev/null; then
	    oc patch pv "$PV_NAME" -p '{"spec":{"claimRef":null},"metadata":{"finalizers":null}}' --type=merge 2>/dev/null || true
	        oc delete pv "$PV_NAME" --wait=false 2>/dev/null || true
		    echo "[OK] Retained PV '$PV_NAME' removed."
fi

for pv in $(oc get pv -o jsonpath='{range .items[?(@.spec.claimRef.namespace=="'"$PROJECT"'")]}{.metadata.name}{" "}{end}' 2>/dev/null || true); do
	    oc patch pv "$pv" -p '{"spec":{"claimRef":null},"metadata":{"finalizers":null}}' --type=merge 2>/dev/null || true
	        oc delete pv "$pv" --wait=false 2>/dev/null || true
		    echo "[OK] PV '$pv' removed."
	    done

	    oc project default &>/dev/null || true
	    rm -rf ~/q5-clean ~/wind-img

	    echo "================================================================="
	    echo " Q5 Destroy complete."
	    echo "================================================================="

