#!/usr/bin/env bash
# DO370 Q1 Clean-Slate Reset Script (with finalizer & worker disk cleanup)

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

# 1. Annotate StorageCluster for forced cleanup
if oc get storagecluster ocs-storagecluster -n openshift-storage &>/dev/null; then
	    echo "[1/7] Annotating StorageCluster for cleanup..."
	        oc annotate storagecluster ocs-storagecluster -n openshift-storage \
			        uninstall.ocs.openshift.io/cleanup-policy="delete" \
				        uninstall.ocs.openshift.io/mode="forced" --overwrite &>/dev/null || true

		    echo "[2/7] Deleting StorageSystem and StorageCluster..."
		        oc delete storagesystem --all -n openshift-storage --timeout=60s --wait=false 2>/dev/null || true
			    oc delete storagecluster --all -n openshift-storage --timeout=60s --wait=false 2>/dev/null || true
fi

# 2. Remove odf-console plugin if present
PLUGINS=$(oc get console.operator cluster -o jsonpath='{.spec.plugins}' 2>/dev/null || true)
if [[ "$PLUGINS" == *"odf-console"* ]]; then
	    echo "[3/7] Removing 'odf-console' from console.operator cluster..."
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

# 3. Delete Local Storage CRs
echo "[4/7] Deleting Local Storage CRs..."
for ns in openshift-local-storage openshift-storage; do
	    oc delete localvolumeset --all -n "$ns" --timeout=30s --wait=false 2>/dev/null || true
	        oc delete localvolumediscovery --all -n "$ns" --timeout=30s --wait=false 2>/dev/null || true
		    oc delete localvolume --all -n "$ns" --timeout=30s --wait=false 2>/dev/null || true
	    done

	    # 4. Delete Subscriptions, CSVs, and OperatorGroups
	    echo "[5/7] Deleting Subscriptions, ClusterServiceVersions, and OperatorGroups..."
	    for ns in openshift-storage openshift-local-storage; do
		        if oc get ns "$ns" &>/dev/null; then
				        oc delete subscription --all -n "$ns" --timeout=30s --wait=false 2>/dev/null || true
					        oc delete csv --all -n "$ns" --timeout=30s --wait=false 2>/dev/null || true
						        oc delete operatorgroup --all -n "$ns" --timeout=30s --wait=false 2>/dev/null || true
							    fi
						    done

						    # 5. Delete StorageClasses and local PVs
						    echo "[6/7] Deleting LSO/ODF StorageClasses and local PVs..."
						    for sc in lso-volumeset ocs-storagecluster-ceph-rbd ocs-storagecluster-ceph-rbd-virtualization ocs-storagecluster-cephfs ocs-storagecluster-ceph-rgw openshift-storage.noobaa.io; do
							        oc delete storageclass "$sc" --timeout=30s --wait=false 2>/dev/null || true
							done

							for pv in $(oc get pv -o jsonpath='{range .items[?(@.spec.storageClassName=="lso-volumeset")]}{.metadata.name}{" "}{end}' 2>/dev/null); do
								    oc patch pv "$pv" -p '{"spec":{"claimRef":null,"finalizers":null}}' --type=merge 2>/dev/null || true
								        oc delete pv "$pv" --timeout=30s --wait=false 2>/dev/null || true
								done

								# 6. Remove ODF node labels, clear resource/namespace finalizers, and clean worker disks
								echo "[7/7] Removing node labels, deleting namespaces, and cleaning worker disks..."
								oc label nodes -l cluster.ocs.openshift.io/openshift-storage cluster.ocs.openshift.io/openshift-storage- 2>/dev/null || true
								oc delete ns openshift-storage openshift-local-storage --timeout=30s --wait=false 2>/dev/null || true
								sleep 5

								for ns in openshift-storage openshift-local-storage; do
									    if oc get ns "$ns" &>/dev/null; then
										            for r in $(oc api-resources --verbs=list,patch --namespaced -o name 2>/dev/null); do
												                for obj in $(oc get "$r" -n "$ns" -o name 2>/dev/null); do
															                oc patch "$obj" -n "$ns" -p '{"metadata":{"finalizers":null}}' --type=merge 2>/dev/null || true
																	            done
																		            done
																			            oc get ns "$ns" -o json | python3 -c '
																				    import sys, json
																				    d = json.load(sys.stdin)
																				    d["spec"]["finalizers"] = []
																				    print(json.dumps(d))
																				    ' | oc replace --raw "/api/v1/namespaces/$ns/finalize" -f - &>/dev/null || true
																				        fi
																				done

																				for w in worker01 worker02 worker03; do
																					    ssh -o StrictHostKeyChecking=accept-new lab@utility \
																						            "ssh -o StrictHostKeyChecking=accept-new -i ~/.ssh/lab_rsa core@$w 'sudo -i bash -s'" <<'EOF' 2>/dev/null || true
rm -rf /mnt/local-storage/*
if [[ -b /dev/sdb ]]; then
    wipefs -a /dev/sdb || true
    dd if=/dev/zero of=/dev/sdb bs=1M count=100 conv=fsync status=none || true
    fi
EOF
done

echo "================================================================="
echo " Reset complete. Verify with:"
echo "   oc get ns | grep -E 'openshift-storage|openshift-local-storage'"
echo "   oc get sc"
echo "================================================================="

