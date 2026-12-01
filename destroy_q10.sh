#!/usr/bin/env bash
set -uo pipefail

echo "=============================================="
echo "   Cleaning up EX370 Question 10 Environment"
echo "=============================================="

# 1. Delete OADP CRs & Secrets
oc delete restore --all -n openshift-adp --ignore-not-found
oc delete backup --all -n openshift-adp --ignore-not-found
oc delete dpa --all -n openshift-adp --ignore-not-found
oc delete obc --all -n openshift-adp --ignore-not-found
oc delete secret cloud-credentials -n openshift-adp --ignore-not-found

# 2. Uninstall OADP Operator (Subscription, CSV, OperatorGroup) & Namespace
oc delete subscription --all -n openshift-adp --ignore-not-found
oc delete csv --all -n openshift-adp --ignore-not-found
oc delete operatorgroup --all -n openshift-adp --ignore-not-found
oc delete project openshift-adp --ignore-not-found

# 3. Remove CSI VolumeSnapshotClass Label
oc label volumesnapshotclass velero.io/csi-volumesnapshot-class- --all 2>/dev/null || true

# 4. Delete Application Projects & Local Data
oc delete project quotes --ignore-not-found
oc delete project quotes-restore --ignore-not-found

sudo rm -rf /home/opsadm/data 2>/dev/null || rm -rf "$HOME/data"

echo "=============================================="
echo "   Q10 Complete Cleanup Done!"
echo "=============================================="

