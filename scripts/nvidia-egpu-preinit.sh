#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
#
# Conservative stability setup for the documented Thunderbolt eGPU path.
# It does NOT create extra PCIe lanes. The enclosure/tunnel already limits it to x4.
# It requests PCIe Gen2 only on the downstream bridge and GPU, then asks for retraining.
#
# IMPORTANT: This was validated only on the documented 00:07.0 -> 02:00.0 ->
# 03:00.0 -> 04:00.0 topology. Do not use it blindly on a different PC.

set -u

LOGTAG=nvidia-egpu-preinit
PATH_DEVS=(0000:00:07.0 0000:02:00.0 0000:03:00.0 0000:04:00.0)
SPEED_DEVS=(0000:03:00.0 0000:04:00.0)

log() {
  local msg="$LOGTAG: $*"
  logger -t "$LOGTAG" "$*" 2>/dev/null || true
  echo "$msg" >&2
  { printf '%s %s\n' "$(date -Is)" "$msg" >> /var/log/nvidia-egpu-preinit.log; } 2>/dev/null || true
}

hex_or_zero() {
  local v="$1"
  if [[ "$v" =~ ^[0-9a-fA-F]+$ ]]; then
    printf '%d' "0x$v"
  else
    printf '0'
  fi
}

write_sysfs() {
  local path="$1" value="$2"
  if [ -e "$path" ]; then
    echo "$value" > "$path" 2>/dev/null \
      && log "$path <- $value" \
      || log "WARN failed write $path <- $value"
  fi
}

clear_aspm() {
  local dev="$1" short="${dev#0000:}" old dec new
  old=$(setpci -s "$short" CAP_EXP+10.w 2>/dev/null || true)
  [ -n "$old" ] || return 0
  dec=$(hex_or_zero "$old")

  # Link Control bits 1:0 are ASPM Control. Clear them; keep other bits unchanged.
  new=$((dec & ~0x3))
  printf -v newhex '%04x' "$new"
  setpci -s "$short" CAP_EXP+10.w="$newhex" 2>/dev/null \
    && log "$dev LnkCtl ASPM clear $old->$newhex" \
    || log "WARN failed ASPM clear on $dev"
}

set_target_gen2_and_retrain() {
  local dev="$1" short="${dev#0000:}" old dec new ctl decctl newctl

  old=$(setpci -s "$short" CAP_EXP+30.w 2>/dev/null || true)
  [ -n "$old" ] || return 0
  dec=$(hex_or_zero "$old")

  # Link Control 2, bits 3:0 = target link speed.
  # 0x2 means PCIe Gen2 / 5.0 GT/s. Do NOT change this to 0x3 or 0x4 here.
  new=$(((dec & ~0xf) | 0x2))
  printf -v newhex '%04x' "$new"
  setpci -s "$short" CAP_EXP+30.w="$newhex" 2>/dev/null \
    && log "$dev LnkCtl2 target Gen2 $old->$newhex" \
    || log "WARN failed target Gen2 on $dev"

  ctl=$(setpci -s "$short" CAP_EXP+10.w 2>/dev/null || true)
  [ -n "$ctl" ] || return 0
  decctl=$(hex_or_zero "$ctl")

  # Link Control bit 5 = Retrain Link.
  newctl=$((decctl | 0x20))
  printf -v newctlhex '%04x' "$newctl"
  setpci -s "$short" CAP_EXP+10.w="$newctlhex" 2>/dev/null \
    && log "$dev retrain request $ctl->$newctlhex" \
    || log "WARN failed retrain on $dev"
}

log 'starting'
for dev in "${PATH_DEVS[@]}"; do
  base="/sys/bus/pci/devices/$dev"
  [ -e "$base" ] || continue
  write_sysfs "$base/power/control" on
  write_sysfs "$base/d3cold_allowed" 0
  clear_aspm "$dev"
done

for dev in "${SPEED_DEVS[@]}"; do
  [ -e "/sys/bus/pci/devices/$dev" ] || continue
  set_target_gen2_and_retrain "$dev"
done

sleep 1
for dev in "${PATH_DEVS[@]}"; do
  base="/sys/bus/pci/devices/$dev"
  [ -e "$base" ] || continue
  spd=$(cat "$base/current_link_speed" 2>/dev/null || true)
  wid=$(cat "$base/current_link_width" 2>/dev/null || true)
  log "$dev link speed=${spd:-unknown} width=${wid:-unknown}"
done
log 'done'
