#!/usr/bin/env bash
# 01-prep-worker-disks.sh
# Format /dev/vdb on each worker and mount it at /var/lib/longhorn.
# Run on: eks-management VM (uses SSH to reach workers).
#
# Each worker has a 50 GB secondary VirtIO disk attached as /dev/vdb.
# Longhorn will use /var/lib/longhorn as its data path.

set -euo pipefail

WORKERS=(eksa-w1 eksa-w2 eksa-w3)
SSH_USER="${SSH_USER:-ec2-user}"
DISK="${DISK:-/dev/vdb}"
MOUNT="${MOUNT:-/var/lib/longhorn}"

prep_remote() {
  cat <<'REMOTE_SCRIPT'
set -euo pipefail

DISK="${1:-/dev/vdb}"
MOUNT="${2:-/var/lib/longhorn}"

if [[ ! -b "$DISK" ]]; then
  echo "ERROR: $DISK does not exist on $(hostname)" >&2
  echo "       Verify the secondary disk is attached in Proxmox" >&2
  exit 1
fi

if lsblk -no MOUNTPOINT "$DISK" | grep -q .; then
  echo "WARN: $DISK already mounted somewhere — skipping format on $(hostname)"
  exit 0
fi

if sudo blkid "$DISK" 2>/dev/null; then
  echo "WARN: $DISK already has a filesystem — skipping format on $(hostname)"
  echo "      To force reformat, manually run: sudo wipefs -a $DISK"
else
  echo "==> Formatting $DISK as ext4 on $(hostname)"
  sudo mkfs.ext4 -F "$DISK"
fi

sudo mkdir -p "$MOUNT"
if mountpoint -q "$MOUNT"; then
  echo "==> $MOUNT already mounted on $(hostname)"
else
  sudo mount "$DISK" "$MOUNT"
fi

UUID=$(sudo blkid -s UUID -o value "$DISK")
FSTAB_LINE="UUID=$UUID $MOUNT ext4 defaults,nofail,x-systemd.device-timeout=30 0 0"

if ! grep -q "$UUID" /etc/fstab; then
  echo "==> Adding to /etc/fstab on $(hostname)"
  echo "$FSTAB_LINE" | sudo tee -a /etc/fstab >/dev/null
fi

# Longhorn requires open-iscsi
if ! systemctl is-active --quiet iscsid; then
  echo "==> Enabling iscsid on $(hostname)"
  sudo systemctl enable --now iscsid
fi

echo "==> Disk prep complete on $(hostname)"
df -h "$MOUNT" | tail -1
REMOTE_SCRIPT
}

for worker in "${WORKERS[@]}"; do
  echo
  echo "==================================================="
  echo "  Preparing $worker"
  echo "==================================================="
  ssh -o StrictHostKeyChecking=accept-new "${SSH_USER}@${worker}" \
    "bash -s -- $DISK $MOUNT" <<< "$(prep_remote)"
done

echo
echo "==> All workers prepped."
echo "    Verify: for w in eksa-w{1,2,3}; do ssh ${SSH_USER}@\$w 'df -h ${MOUNT}'; done"
