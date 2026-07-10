#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Read-only health report for the known Thunderbolt RTX eGPU path.

set -euo pipefail

PATH_DEVS=(0000:00:07.0 0000:02:00.0 0000:03:00.0 0000:04:00.0)

echo '== NVIDIA =='
nvidia-smi --query-gpu=name,driver_version,pci.bus_id,pstate,power.draw,power.limit,pcie.link.gen.current,pcie.link.gen.max,pcie.link.width.current,pcie.link.width.max --format=csv,noheader

echo
echo '== PCIe path (current speed | current width | maximum speed | maximum width) =='
for dev in "${PATH_DEVS[@]}"; do
  base="/sys/bus/pci/devices/$dev"
  [ -d "$base" ] || continue
  printf '%s: ' "$dev"
  paste -sd ' | ' "$base/current_link_speed" "$base/current_link_width" "$base/max_link_speed" "$base/max_link_width" 2>/dev/null || echo 'unavailable'
done

echo
echo '== systemd =='
systemctl is-enabled nvidia-egpu-postload-clamp.service 2>&1 || true
systemctl is-active nvidia-egpu-postload-clamp.service 2>&1 || true

echo
echo 'Expected stable result on our two NUCs: NVIDIA works, P8 while idle, 150 W cap, and 2.5 GT/s PCIe x4 end-to-end.'
