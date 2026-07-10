# Stable RTX 5060 Ti eGPU on a Mini-PC AI Box

> A simple, conservative setup that stopped our NVIDIA RTX 5060 Ti eGPU from taking down two Intel mini-PCs during boot.

This guide is for a **Linux mini-PC + Thunderbolt/USB4 eGPU enclosure + RTX 5060 Ti**. It documents a working setup validated on two Debian 13 mini-PC AI boxes.

Both test systems boot normally, expose the GPU to Docker, idle in **P8**, and apply a **150 W** power cap.

## The short version

Imagine PCIe as a road between the PC and the GPU.

We tried to make the road faster (Gen4). Both NUCs then failed to boot. So we deliberately chose the boring, stable road:

- use the eGPU's existing **×4 Thunderbolt tunnel**
- ask the downstream bridge/GPU to use conservative **PCIe Gen2** settings
- turn off PCIe ASPM power-saving only on this known eGPU path
- block the GPU from entering the troublesome deep-off state (`D3cold`)
- limit the GPU to **150 W**

**Important correction:** the script does **not** set the lane count to ×4. The Thunderbolt/eGPU hardware path was already ×4. The script only changes the *requested link generation* on two downstream devices.

On our hardware, the final *live* path reports **2.5 GT/s PCIe ×4** (PCIe Gen1 ×4) because the upstream Thunderbolt/root ports are the real limit. That is expected and stable.

## ⚠️ Read this first

This is a real, tested fix — but it is **not a universal eGPU recipe**.

It is appropriate only when your PCIe topology matches this one:

```text
00:07.0  →  02:00.0  →  03:00.0  →  04:00.0 NVIDIA GPU
```

Do **not** replace `0x2` with `0x3` (Gen3) or `0x4` (Gen4) just because it sounds better. In our test, changing one number from `0x2` to `0x4` made **both NUCs fail to boot**. We restored the Gen2 scripts from backups and stopped experimenting.

Have local console/recovery access before installing anything that runs at boot.

---

## What you need

- Debian/Ubuntu-like Linux system
- NVIDIA driver working already: `nvidia-smi` must show the GPU
- `pciutils` package for `setpci`
- A Thunderbolt/USB4 eGPU enclosure whose PCIe addresses match the topology above
- Root/sudo access
- A backup plan: SSH is not enough if a boot-time eGPU tweak breaks startup

Install the one package these scripts need:

```bash
sudo apt update
sudo apt install pciutils
```

## Step 1: Check your GPU first

Run:

```bash
nvidia-smi
```

You should see an NVIDIA GPU. If this fails, stop here: fix the NVIDIA driver before using this guide.

Then inspect the PCIe path:

```bash
for d in 0000:00:07.0 0000:02:00.0 0000:03:00.0 0000:04:00.0; do
  [ -d /sys/bus/pci/devices/$d ] || continue
  printf '%s: ' "$d"
  paste -sd ' | ' /sys/bus/pci/devices/$d/{current_link_speed,current_link_width,max_link_speed,max_link_width}
done
```

On our two NUCs this showed:

| PCIe address | Current link | Maximum link | Meaning |
|---|---:|---:|---|
| `00:07.0` | 2.5 GT/s ×4 | 2.5 GT/s ×4 | upstream Thunderbolt/root limit |
| `02:00.0` | 2.5 GT/s ×4 | 2.5 GT/s ×4 | upstream path limit |
| `03:00.0` | 2.5 GT/s ×4 | 16.0 GT/s ×4 | eGPU bridge |
| `04:00.0` | 2.5 GT/s ×4 | 32.0 GT/s ×8 | RTX 5060 Ti endpoint |

If your addresses differ, **do not install this unchanged**. The device list in `scripts/nvidia-egpu-preinit.sh` must be adapted carefully for your actual path.

## Step 2: Get this guide

```bash
git clone https://github.com/mmhorda/ai-box-rtx-5060ti-egpu-guide.git
cd ai-box-rtx-5060ti-egpu-guide
```

Check that the scripts are valid Bash before installing:

```bash
bash -n scripts/*.sh
```

No output means the syntax is okay.

## Step 3: Make a backup

These commands create a small rescue folder containing any existing files that this guide will replace:

```bash
sudo mkdir -p /root/nvidia-egpu-backup
sudo cp -a \
  /usr/local/sbin/nvidia-egpu-preinit.sh \
  /usr/local/bin/nvidia-egpu-power-init.sh \
  /usr/local/bin/verify-nvidia-egpu.sh \
  /etc/systemd/system/nvidia-egpu-postload-clamp.service \
  /etc/udev/rules.d/99-nvidia-egpu-power.rules \
  /root/nvidia-egpu-backup/ 2>/dev/null || true
```

## Step 4: Install

The installer intentionally refuses to run unless you type the long confirmation variable. That is there to make accidental copy/paste harder.

```bash
sudo I_UNDERSTAND_THIS_IS_FOR_THE_DOCUMENTED_TOPOLOGY=yes ./scripts/install.sh
```

It installs:

| File | Job |
|---|---|
| `scripts/nvidia-egpu-preinit.sh` | Keeps the known eGPU PCIe path awake, disables ASPM, blocks D3cold, asks two devices for Gen2, and retrains the link |
| `scripts/nvidia-egpu-power-init.sh` | Enables NVIDIA persistence mode and keeps retrying until the GPU has a 150 W cap |
| `systemd/nvidia-egpu-postload-clamp.service` | Runs both scripts after the NVIDIA driver and Docker are available |
| `udev/99-nvidia-egpu-power.rules` | Re-applies the 150 W limit when the NVIDIA driver binds |
| `scripts/verify-egpu.sh` | Safe, read-only health check |

The installer does **not** reboot your PC.

## Step 5: Reboot and verify

Reboot only when you have a way back in if something goes wrong:

```bash
sudo reboot
```

After boot:

```bash
sudo /usr/local/bin/verify-nvidia-egpu.sh
```

A healthy result on our setup includes:

```text
NVIDIA GeForce RTX 5060 Ti, ... P8, ~5–8 W, 150.00 W, 1, 2, 4, 8
2.5 GT/s PCIe | 4 | 2.5 GT/s PCIe | 4
enabled
active
```

What those numbers mean:

- **P8**: idle/low-power state — good
- **150.00 W**: power cap applied — good
- **`1, 2, 4, 8`** from NVIDIA: current Gen1, max Gen2 as seen by NVIDIA, current ×4, max ×8 reported by the GPU
- **`2.5 GT/s PCIe ×4`**: stable, conservative live path on these NUCs
- **`enabled` + `active`**: boot service is installed and ran

## Docker test (optional)

If you use the GPU for AI containers, prove Docker can see it:

```bash
docker run --rm --gpus all nvidia/cuda:13.0.2-base-ubuntu24.04 nvidia-smi
```

If it prints the RTX 5060 Ti, the host-to-Docker GPU path works.

---

## What the dangerous one-line change was

The stable script contains this line:

```bash
new=$(((dec & ~0xf) | 0x2))
```

The final `0x2` means **PCIe Gen2 / 5.0 GT/s**.

| Value | Requested PCIe generation |
|---:|---|
| `0x1` | Gen1 / 2.5 GT/s |
| `0x2` | Gen2 / 5.0 GT/s — **our stable setting** |
| `0x3` | Gen3 / 8.0 GT/s — untested here |
| `0x4` | Gen4 / 16.0 GT/s — **caused boot failures on both NUCs** |

The script also sets PCIe Link Control bit 5 (`0x20`) to request a retrain. That is why a tiny configuration change can have a big result.

## How to undo it

If the system still boots, disable the service first:

```bash
sudo systemctl disable --now nvidia-egpu-postload-clamp.service
```

Then remove the installed files:

```bash
sudo rm -f \
  /usr/local/sbin/nvidia-egpu-preinit.sh \
  /usr/local/bin/nvidia-egpu-power-init.sh \
  /usr/local/bin/verify-nvidia-egpu.sh \
  /etc/systemd/system/nvidia-egpu-postload-clamp.service \
  /etc/udev/rules.d/99-nvidia-egpu-power.rules
sudo systemctl daemon-reload
sudo udevadm control --reload-rules
```

If you made the backup in Step 3, restore it before rebooting:

```bash
sudo cp -a /root/nvidia-egpu-backup/. /
sudo systemctl daemon-reload
sudo udevadm control --reload-rules
```

If the PC does **not** boot, use a local console/recovery shell, mount the system disk, and remove or restore the same files. That is exactly why this guide tells you to back up first.

## Real tested outcome

Tested after the fix on two Debian 13 mini-PC AI boxes:

| Check | Result |
|---|---|
| GPU | NVIDIA GeForce RTX 5060 Ti 16 GB |
| NVIDIA driver | `610.43.02` |
| GPU state at idle | P8 |
| Power draw at idle | approximately 5–8 W |
| Power cap | 150 W |
| Live eGPU path | 2.5 GT/s PCIe ×4 (Gen1 ×4) |
| Service | enabled and active |
| Docker GPU visibility | working |

## Why not chase more speed?

Because a stable AI box beats a slightly faster AI box that randomly turns into a brick.

Thunderbolt eGPU bandwidth is not like a normal desktop PCIe slot. The GPU advertises bigger capabilities, but the **whole route** matters. In this setup the tunnel upstream is ×4 and limits the final result. For AI inference, the GPU's VRAM and compute still do the heavy work; the conservative link avoided the catastrophic boot/hang behavior we saw at higher requested generations.

## License

MIT — see [LICENSE](LICENSE).
