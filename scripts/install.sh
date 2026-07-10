#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Install only after you completed README.md and verified the exact PCIe topology.

set -euo pipefail

if [ "${I_UNDERSTAND_THIS_IS_FOR_THE_DOCUMENTED_TOPOLOGY:-}" != 'yes' ]; then
  cat >&2 <<'EOF'
Refusing to install.

This is not a universal NVIDIA/eGPU fix. It writes a boot-time service that
changes PCIe power-management and asks the known bridge/GPU path for Gen2.
Read README.md, confirm the PCIe addresses, make backups, then run:

  sudo I_UNDERSTAND_THIS_IS_FOR_THE_DOCUMENTED_TOPOLOGY=yes ./scripts/install.sh
EOF
  exit 2
fi

repo_root=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)

install -D -m 0755 "$repo_root/scripts/nvidia-egpu-preinit.sh" /usr/local/sbin/nvidia-egpu-preinit.sh
install -D -m 0755 "$repo_root/scripts/nvidia-egpu-power-init.sh" /usr/local/bin/nvidia-egpu-power-init.sh
install -D -m 0755 "$repo_root/scripts/verify-egpu.sh" /usr/local/bin/verify-nvidia-egpu.sh
install -D -m 0644 "$repo_root/systemd/nvidia-egpu-postload-clamp.service" /etc/systemd/system/nvidia-egpu-postload-clamp.service
install -D -m 0644 "$repo_root/udev/99-nvidia-egpu-power.rules" /etc/udev/rules.d/99-nvidia-egpu-power.rules

systemctl daemon-reload
udevadm control --reload-rules
systemctl enable nvidia-egpu-postload-clamp.service

echo 'Installed. Do NOT reboot until you have read the rollback section in README.md.'
echo 'When ready, reboot, then run: sudo /usr/local/bin/verify-nvidia-egpu.sh'
