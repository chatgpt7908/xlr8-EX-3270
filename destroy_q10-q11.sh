#!/usr/bin/env bash
set -uo pipefail

echo "=================================================="
echo "   Cleaning up EX370 Q10 & Q11 Environment"
echo "=================================================="

# 1. Delete Restores, Backups, DPAs, OBCs & Secrets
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

# 4. Delete Both Application Projects ('quotes' and 'restituo') & Local Data
oc delete project quotes --ignore-not-found
oc delete project restituo --ignore-not-found

sudo rm -rf /home/opsadm/data 2>/dev/null || rm -rf "$HOME/data"

echo "=================================================="
echo "   Q10 & Q11 Complete Cleanup Done!"
echo "=================================================="

