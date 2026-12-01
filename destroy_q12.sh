#!/usr/bin/env bash
set -uo pipefail

echo "=================================================="
echo "   Cleaning up EX370 Question 12 Environment"
echo "=================================================="

oc delete obc --all -n museum --ignore-not-found
oc delete project museum --ignore-not-found
sudo rm -rf /home/opsadm

echo "=================================================="
echo "   Q12 Cleanup Complete!"
echo "=================================================="

