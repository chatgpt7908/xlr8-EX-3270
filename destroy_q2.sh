#!/usr/bin/env bash
# DO370 Q2 Clean-Slate Reset Script

set -u

echo "================================================================="
echo " Resetting Q2: Removing project 'wenzentu'"
echo "================================================================="

if ! oc whoami &>/dev/null; then
	    oc login -u admin -p redhatocp https://api.ocp4.example.com:6443 &>/dev/null || {
		            echo "[ERROR] Not logged in to OpenShift cluster."
	            exit 1
		        }
fi

if oc get project wenzentu &>/dev/null; then
	    oc delete project wenzentu --wait=true --timeout=120s
	        echo "[OK] Project 'wenzentu' and all its RBAC/LimitRange objects deleted."
	else
		    echo "[INFO] Project 'wenzentu' does not exist; already clean."
fi

# Switch back to default project so current oc context isn't stuck on deleted project
oc project default &>/dev/null || true

echo "================================================================="
echo " Q2 Reset complete."
echo "================================================================="

