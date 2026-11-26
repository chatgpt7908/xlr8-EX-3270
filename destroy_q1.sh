#!/usr/bin/env bash
# DO370 Q1 Clean-Slate Reset Script
# Removes ODF StorageCluster, LSO resources, operators, node labels, and namespaces.

set -u

echo "================================================================="
echo " Resetting Q1: OpenShift Data Foundation & Local Storage"
echo "================================================================="

if ! oc whoami &>/dev/null; then
	    oc login -u admin -p redhatocp https://api.ocp4.example.com:6443 &>/dev/null || {
		            echo "[ERROR] Not logged in to OpenShift cluster."
	            exit 1
		        }
fi

# 1. Annotate StorageCluster for forced cleanup so it does not hang on PVCs/OBCs
if oc get storagecluster ocs-storagecluster -n openshift-storage &>/dev/null; then
	    echo "[1/7] Annotating StorageCluster for cleanup..."
	        oc annotate storagecluster ocs-storagecluster -n openshift-storage \
			        uninstall.ocs.openshift.io/cleanup-policy="delete" \
				        uninstall.ocs.openshift.io/mode="forced" --overwrite &>/dev/null || true

		    echo "[2/7] Deleting StorageSystem and StorageCluster..."
		        oc delete storagesystem --all -n openshift-storage --timeout=120s 2>/dev/null || true
			    oc delete storagecluster --all -n openshift-storage --timeout=180s 2>/dev/null || true
fi

# 2. Remove odf-console plugin if present
PLUGINS=$(oc get console.operator cluster -o jsonpath='{.spec.plugins}' 2>/dev/null || true)
if [[ "$PLUGINS" == *"odf-console"* ]]; then
	    echo "[3/7] Removing 'odf-console' from console.operator cluster..."
	        oc adm policy remove-cluster-role-from-user &>/dev/null || true
		    # Remove odf-console safely via python3 if available, otherwise fallback
		        python3 - <<'EOF' 2>/dev/null || true
import json, subprocess
out = subprocess.check_output(["oc", "get", "console.operator", "cluster", "-o", "json"])
obj = json.loads(out)
plugins = obj.get("spec", {}).get("plugins", [])
if "odf-console" in plugins:
    plugins.remove("odf-console")
    patch = json.dumps([{"op": "replace", "path": "/spec/plugins", "value": plugins}])
    subprocess.run(["oc", "patch", "console.operator", "cluster", "--type=json", "-p", patch], check=False)
EOF
fi

# 3. Delete LocalVolumeSet, LocalVolumeDiscovery, and LocalVolume resources
echo "[4/7] Deleting Local Storage CRs..."
oc delete localvolumeset --all -n openshift-local-storage --timeout=90s 2>/dev/null || true
oc delete localvolumediscovery --all -n openshift-local-storage --timeout=90s 2>/dev/null || true
oc delete localvolume --all -n openshift-local-storage --timeout=90s 2>/dev/null || true

# 4. Delete Subscriptions, CSVs, and OperatorGroups in both namespaces
echo "[5/7] Deleting Subscriptions, ClusterServiceVersions, and OperatorGroups..."
for ns in openshift-storage openshift-local-storage; do
	    if oc get ns "$ns" &>/dev/null; then
		            oc delete subscription --all -n "$ns" --timeout=60s 2>/dev/null || true
			            oc delete csv --all -n "$ns" --timeout=60s 2>/dev/null || true
				            oc delete operatorgroup --all -n "$ns" --timeout=60s 2>/dev/null || true
					        fi
					done

					# 5. Delete StorageClasses created by LSO/ODF (keep pre-existing nfs-storage)
					echo "[6/7] Deleting LSO/ODF StorageClasses and local PVs..."
					for sc in lso-volumeset ocs-storagecluster-ceph-rbd ocs-storagecluster-ceph-rbd-virtualization ocs-storagecluster-cephfs ocs-storagecluster-ceph-rgw openshift-storage.noobaa.io; do
						    oc delete storageclass "$sc" --timeout=60s 2>/dev/null || true
					    done

					    # Delete PVs tied to lso-volumeset or local storage
					    for pv in $(oc get pv -o jsonpath='{range .items[?(@.spec.storageClassName=="lso-volumeset")]}{.metadata.name}{" "}{end}' 2>/dev/null); do
						        oc patch pv "$pv" -p '{"spec":{"claimRef":null}}' --type=merge 2>/dev/null || true
							    oc delete pv "$pv" --timeout=60s 2>/dev/null || true
						    done

						    # 6. Remove ODF node labels and delete namespaces
						    echo "[7/7] Removing node labels and deleting namespaces..."
						    oc label nodes -l cluster.ocs.openshift.io/openshift-storage cluster.ocs.openshift.io/openshift-storage- 2>/dev/null || true
						    oc delete ns openshift-storage openshift-local-storage --timeout=180s 2>/dev/null || true

						    # Clear finalizers only if a namespace is stuck in Terminating
						    for ns in openshift-storage openshift-local-storage; do
							        if oc get ns "$ns" &>/dev/null; then
									        echo "[WARN] Namespace '$ns' still present; clearing finalizers..."
										        oc get ns "$ns" -o json | python3 -c '
											import sys, json
											d = json.load(sys.stdin)
											d["spec"]["finalizers"] = []
											print(json.dumps(d))
											' | oc replace --raw "/api/v1/namespaces/$ns/finalize" -f - &>/dev/null || true
											    fi
										    done

										    echo "================================================================="
										    echo " Reset complete. Verify with:"
										    echo "   oc get ns | grep -E 'openshift-storage|openshift-local-storage'"
										    echo "   oc get sc"
										    echo "================================================================="

