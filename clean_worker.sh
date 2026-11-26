#!/usr/bin/env bash
# Follows manual path: workstation -> lab@utility -> core@workerXX (-i ~/.ssh/lab_rsa) -> sudo -i
# Usage:
#   ./clean_workers_via_utility.sh check   # Inspect disks & /mnt/local-storage on all workers
#   ./clean_workers_via_utility.sh clean   # Remove /mnt/local-storage symlinks & wipe /dev/sdb on all workers

set -u

MODE="${1:-check}"
WORKERS=("worker01" "worker02" "worker03")

if [[ "$MODE" != "check" && "$MODE" != "clean" ]]; then
	    echo "Usage: $0 [check|clean]"
	        exit 1
fi

# Refresh known_hosts entry for utility if host key changed after lab recreate
ssh-keygen -R utility &>/dev/null || true
ssh-keygen -R utility.lab.example.com &>/dev/null || true
ssh-keygen -R 172.25.250.253 &>/dev/null || true

for w in "${WORKERS[@]}"; do
	    echo "================================================================="
	        echo " Worker: $w (via lab@utility -> core@$w -> sudo -i)"
		    echo "================================================================="

		        if [[ "$MODE" == "check" ]]; then
				        ssh -o StrictHostKeyChecking=accept-new lab@utility \
						            "ssh -o StrictHostKeyChecking=accept-new -i ~/.ssh/lab_rsa core@$w 'sudo -i bash -s'" <<'EOF'
echo "--- lsblk ---"
lsblk -o NAME,MAJ:MIN,RM,SIZE,RO,TYPE,MOUNTPOINTS
echo "--- /mnt/local-storage ---"
ls -la /mnt/local-storage 2>/dev/null || echo "Directory does not exist"
echo "--- wipefs /dev/sdb ---"
wipefs -p /dev/sdb 2>/dev/null || true
EOF
    else
	            ssh -o StrictHostKeyChecking=accept-new lab@utility \
			                "ssh -o StrictHostKeyChecking=accept-new -i ~/.ssh/lab_rsa core@$w 'sudo -i bash -s'" <<'EOF'
set -e
# 1. Remove leftover symlinks / directories created by Local Storage Operator
rm -rf /mnt/local-storage/*

# 2. Wipe signatures and zero first 100 MiB of /dev/sdb (confirm /dev/sdb is not root disk)
if [[ -b /dev/sdb ]]; then
    wipefs -a /dev/sdb || true
    dd if=/dev/zero of=/dev/sdb bs=1M count=100 conv=fsync status=none
    echo "Cleaned /mnt/local-storage and wiped /dev/sdb on $(hostname)"
else
    echo "WARNING: /dev/sdb not found on $(hostname)"
    fi
EOF
    fi
done

