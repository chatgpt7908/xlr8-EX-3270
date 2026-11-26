#!/usr/bin/env bash
# Q6 Destroy Script: Removes project 'dashy', PVC 'dashy-pvc' (clearing finalizers), PVs, and local build folder

set -u

PROJECT="dashy"
PVC_NAME="dashy-pvc"

cd "$HOME"

echo "================================================================="
echo " Destroying Q6 Resources (Project: $PROJECT, PVC: $PVC_NAME)"
echo "================================================================="

if ! oc whoami &>/dev/null; then
	    oc login -u admin -p redhatocp https://api.ocp4.example.com:6443 &>/dev/null || {
		            echo "[ERROR] Not logged in to OpenShift cluster."
	            exit 1
		        }
fi

PV_NAME=$(oc get pvc "$PVC_NAME" -n "$PROJECT" -o jsonpath='{.spec.volumeName}' 2>/dev/null || true)

if oc get project "$PROJECT" &>/dev/null; then
	    oc delete route,svc,deployment,bc,is --all -n "$PROJECT" --wait=false 2>/dev/null || true

	        for p in $(oc get pvc -n "$PROJECT" -o jsonpath='{.items[*].metadata.name}' 2>/dev/null || true); do
			        oc patch pvc "$p" -n "$PROJECT" -p '{"metadata":{"finalizers":null}}' --type=merge 2>/dev/null || true
				        oc delete pvc "$p" -n "$PROJECT" --wait=false 2>/dev/null || true
					    done

					        oc delete project "$PROJECT" --wait=false 2>/dev/null || true
						    sleep 4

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
																		        echo "[OK] Project '$PROJECT' and PVC '$PVC_NAME' cleanup complete."
																		else
																			    echo "[INFO] Project '$PROJECT' already absent."
fi

if [[ -n "$PV_NAME" ]] && oc get pv "$PV_NAME" &>/dev/null; then
	    oc patch pv "$PV_NAME" -p '{"spec":{"claimRef":null},"metadata":{"finalizers":null}}' --type=merge 2>/dev/null || true
	        oc delete pv "$PV_NAME" --wait=false 2>/dev/null || true
		    echo "[OK] PV '$PV_NAME' removed."
fi

for pv in $(oc get pv -o jsonpath='{range .items[?(@.spec.claimRef.namespace=="'"$PROJECT"'")]}{.metadata.name}{" "}{end}' 2>/dev/null || true); do
	    oc patch pv "$pv" -p '{"spec":{"claimRef":null},"metadata":{"finalizers":null}}' --type=merge 2>/dev/null || true
	        oc delete pv "$pv" --wait=false 2>/dev/null || true
		    echo "[OK] PV '$pv' removed."
	    done

	    oc project default &>/dev/null || true
	    rm -rf "$HOME/q6-app"

	    echo "================================================================="
	    echo " Q6 Destroy complete."
	    echo "================================================================="

