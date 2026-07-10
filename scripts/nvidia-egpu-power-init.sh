#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Conservative 150 W power limit for an NVIDIA RTX eGPU.
# Override for a different tested limit: TARGET_W=130 sudo -E ./nvidia-egpu-power-init.sh

set -euo pipefail

TARGET_W="${TARGET_W:-150}"
LOG_TAG=nvidia-egpu-power-init

log() { logger -t "$LOG_TAG" "$*"; echo "$LOG_TAG: $*"; }

# Keep NVIDIA initialized so settings do not disappear between boot and container startup.
/usr/bin/nvidia-smi -pm 1 >/dev/null 2>&1 || log 'persistence mode enable failed/unsupported; continuing'

# An eGPU can take time to become ready. Retry for about two minutes.
for i in $(seq 1 24); do
  if /usr/bin/nvidia-smi -pl "$TARGET_W" >/tmp/nvidia-egpu-power-init.nvidia-smi.log 2>&1; then
    limit=$(/usr/bin/nvidia-smi --query-gpu=power.limit --format=csv,noheader,nounits | head -n1 | awk '{print int($1+0.5)}')
    if [ "$limit" = "$TARGET_W" ]; then
      log "set NVIDIA eGPU power limit to ${TARGET_W}W on attempt $i"
      exit 0
    fi
    log "attempt $i returned success but verified limit=${limit}W"
  else
    rc=$?
    log "attempt $i failed rc=$rc: $(tr '\n' ' ' </tmp/nvidia-egpu-power-init.nvidia-smi.log | cut -c1-220)"
  fi
  sleep 5
done

log "failed to set NVIDIA eGPU power limit to ${TARGET_W}W after retries"
exit 1
