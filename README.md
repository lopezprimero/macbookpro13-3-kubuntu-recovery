# Recovering a 2016 MacBook Pro (A1707) on Kubuntu 26.04

[Español](README.es.md) | [English](README.md)

**Field report — 2026-12-01.** One 15-inch MacBook Pro, model `MacBookPro13,3`, nicknamed Descabezada, with the damaged display assembly removed and an external USB-C/HDMI monitor. This is a record of a successful recovery, not an official package, a universal installer, or a claim of support for all Apple laptops. It is intended to complement the upstream projects rather than replace their instructions.

## Results

| Feature | Observed result |
|---|---|
| Apple T1 initially in recovery (`05ac:1281`) | Regenerated, normal USB ID `05ac:8600` persisted across power cycles |
| Broadcom Wi-Fi | Automatic connection after reboot using a provisional transmit-power timer |
| Touch Bar | Display and touch working; volume and keyboard backlight controls worked in KDE |
| Internal speakers and microphone | Working with external CS8409 DKMS driver; audio confirmed again after final reboot |
| Touch ID | Enrolled two fingers; positive match on left index finger before and after reboot |
| SSH | Remote administration working again after reboot |
| Boot time | systemd reported 13.150 s, versus approximately 154 s before fixes |

PAM, sudo fingerprint authentication, SDDM login and KDE screen unlock were deliberately left unmodified. Camera cannot be tested on this machine; suspend/resume, Bluetooth, long-term stability, thermal behavior and subsequent kernel upgrades were not validated by this report. The final reboot did not separately retest every Touch Bar control or the microphone, though these worked earlier. No claim of biometric security certification is made.

## 0. Environment and safety

Initial system: Kubuntu 24.04.5, HWE kernel `7.0.0-44-generic`. Final system: Kubuntu 26.04.1 (Resolute), same kernel, systemd 259, KDE Plasma. T1 recovery was performed before the distribution upgrade. T1Bridge was built after it. Versions observed: t1-revive 0.1.5; T1Bridge 0.1.12; Ubuntu port package 0.1.12-1; audio driver short commit `1931615`. Exact Git commits for the other three repositories remain to be collected; do not assume their current default branches match this run.

**Before altering partitions or firmware:** preserve the same machine's Apple EFI data, copy it to another device, encrypt the copy, and verify it. Back up Linux data too. Use AC power and a reliable network. Keep a local terminal and password-based recovery access. Do not use firmware from a different Mac. Do not run regeneration on an already healthy T1 just because this report did so. Apple signing availability and tools can change. Read the upstream warnings first. These commands are staged notes, not a script to run blindly.

Never publish raw EFI data, calibration files, serial numbers, ECIDs, tickets, nonces, hardware addresses, biometric state or unredacted restore logs. This repository contains documentation only.

## 1. Recover the T1 firmware

Initial observation: `lsusb` reported `05ac:1281`; the EFI filesystem lacked `EFI/APPLE/EMBEDDEDOS`. The local EFI backup was made before the restore. Confirm the ESP path using `findmnt` and `lsblk`; on this machine it was `/boot/efi`. Example backup commands (adapt paths; keep the archive private):

```bash
mkdir -p ~/respaldo-mac ~/mac-t1
sudo tar -C /boot/efi -czf "$HOME/respaldo-mac/efi-original.tar.gz" EFI
sudo chmod 600 "$HOME/respaldo-mac/efi-original.tar.gz"
sudo tar -tzf "$HOME/respaldo-mac/efi-original.tar.gz" >/dev/null
```

Install the build and ACPI dependencies; consult [t1-revive](https://github.com/niconistal/t1-revive) for the full version-specific prerequisites.

```bash
sudo apt install git build-essential dkms linux-headers-$(uname -r) acpi-call-dkms
sudo modprobe acpi_call
cd ~/mac-t1
git clone https://github.com/niconistal/t1-revive
cd t1-revive
# Select the audited revision corresponding to 0.1.5; verify locally.
bash build.sh
sudo bash bin/t1-revive version
sudo bash bin/t1-revive preflight
sudo bash bin/t1-revive regenerate --dry-run
```

An Arch-specific package check did not apply to Ubuntu; the required dependencies were confirmed manually. Do not ignore other failed checks. After reviewing the dry run and backup, the actual successful command was:

```bash
sudo systemd-inhibit --what=sleep:idle --mode=block \
  --why="Apple T1 firmware recovery" bash bin/t1-revive regenerate
```

All seven stages completed. `lsusb` subsequently reported `05ac:8600`. The generated `combined.memboot`, `FDRData` and `version.plist` were present in the Apple EFI tree. A new root-only EFI archive and SHA256 checksum were created and verified locally. Off-device encrypted backup was recommended but its completion was not recorded. Do that before further partition changes. Cold boot confirmed the normal USB ID persisted. Follow upstream recovery instructions if a stage fails; do not improvise resets or erase saved data.

## 2. Kubuntu upgrade and Wi-Fi

The distribution upgrade was performed from the local graphical terminal, not over SSH. Use the distribution's supported release-upgrade mechanism after making backups. Confirm `uname -r`, `systemctl --version`, `cat /etc/os-release` and `lsusb` before proceeding. The port used here requires systemd >=256.

On 24.04 the observed fix was `sudo iwconfig wlp3s0 txpower 10dBm`. On 26.04 this worked instead:

```bash
sudo iw dev wlp3s0 set txpower fixed 1000
```

The number is in mBm (1000 = 10 dBm); use your own interface name (`iw dev`). This is a machine-specific workaround, not a general Broadcom recommendation. An earlier boot-time service ran too soon and failed with error -5. It was replaced by a oneshot plus timer. The following is a reconstruction of the working configuration, not a byte-for-byte unit export:

```ini
# /etc/systemd/system/wifi-txpower.service
[Unit]
Description=Set Wi-Fi transmit power
After=NetworkManager.service
[Service]
Type=oneshot
ExecStart=/usr/sbin/iw dev wlp3s0 set txpower fixed 1000
TimeoutStartSec=10
```

```ini
# /etc/systemd/system/wifi-txpower.timer
[Unit]
Description=Retry Wi-Fi transmit power setting
[Timer]
OnBootSec=5s
OnUnitInactiveSec=10s
AccuracySec=1s
[Install]
WantedBy=timers.target
```

Disable any previously enabled boot service before replacing it. Then `sudo systemctl daemon-reload` and `sudo systemctl enable --now wifi-txpower.timer`. Check `iw dev wlp3s0 info` and connectivity. The ten-second timer is intentionally documented as provisional; an event-driven alternative has not been tested. Download stalls later in the run were observed, but their cause was not established.

## 3. Build T1Bridge for Ubuntu, without GNOME integration

Projects: [T1Bridge](https://github.com/standardagents/t1bridge), [community Ubuntu packaging](https://github.com/nonderbe/t1bridge-ubuntu). The upstream Arch package is not an Ubuntu package. Review the port's build requirements and scripts at the selected revision. Local layout:

```bash
cd ~/mac-t1
git clone https://github.com/standardagents/t1bridge
git clone https://github.com/nonderbe/t1bridge-ubuntu
cd t1bridge
git checkout v0.1.12
```

Eight Rust binaries were compiled in release mode using `cargo --locked`, four jobs, and the service features for touchbar hardware, keybag relay and authentication broker. Use the port's build script for the exact package recipe; the separate compilation was a validation step. See the port README for the source-path convention; the two sibling repositories were used in this run. The camera was absent, so the successful package build was:

```bash
cd ~/mac-t1/t1bridge-ubuntu
CAMERA=0 ./build-deb.sh
sudo apt install --no-remove ./out/t1bridge-ubuntu_0.1.12-1_amd64.deb
sudo usermod -aG t1bridge "$USER"
sudo systemctl enable t1-touchbar-hw.service
sudo systemctl --global enable t1-touchbar.service
```

The full `t1-switch.sh install` desktop wizard was deliberately not run: it contained GNOME/GDM integration and fingerprint/PAM steps that were not wanted on KDE. The DEB installed DKMS modules `t1_cfgsel`, `appletbdrm`, `apple_t1_ncm`, `apple_t1_socw`, and updated initramfs. Log out/in or reboot to acquire group membership. Check `dkms status` and `sudo t1bridge status`.

### Critical conflict: usbmuxd resets USB configuration

After the first boot, the Touch Bar stayed dark and systemd waited 90 seconds for its DRM device. The USB device existed but had no active configuration. Inspection showed that the installed `39-usbmuxd.rules` contained a match for `5ac/8600/*` which set `bConfigurationValue=0`.

Check first (do not apply if the rule has changed or the device is already functional):

```bash
grep -n '8600' /usr/lib/udev/rules.d/39-usbmuxd.rules
lsusb -d 05ac:8600
```

The tested workaround copied the vendor rule to `/etc` with only the conflicting match removed. If a local file already exists, back it up and merge rather than overwrite it. Inspect the diff before proceeding:

```bash
sed 's#|5ac/8600/\*##g' /usr/lib/udev/rules.d/39-usbmuxd.rules > /tmp/39-usbmuxd.rules.review
diff -u /usr/lib/udev/rules.d/39-usbmuxd.rules /tmp/39-usbmuxd.rules.review
# Only after confirming the intended removal:
sudo install -m 644 /tmp/39-usbmuxd.rules.review /etc/udev/rules.d/39-usbmuxd.rules
sudo udevadm control --reload-rules
```

On this machine the T1 was at `1-3`. **Identify your own USB path and verify both `idVendor=05ac` and `idProduct=8600` before writing anything.** With the device idle, the following selected configuration 2 in this run:

```bash
cat /sys/bus/usb/devices/1-3/{idVendor,idProduct,bConfigurationValue}
# Only if the IDs and path above match:
echo 2 | sudo tee /sys/bus/usb/devices/1-3/bConfigurationValue
```

Touch Bar lit immediately; the configuration persisted after cold boot. KDE volume and keyboard brightness controls worked without a GNOME desktop provider. This local udev override shadows future vendor rule updates: review it after upgrading usbmuxd, and remove it if upstream resolves the conflict (only remove the file if it was created solely for this workaround). Do not run the sysfs write during fingerprint operations.

## 4. Internal audio (separate from T1Bridge)

ALSA/PipeWire detected the Intel HDA CS8409 analog audio device but speakers were silent. The AMD HDMI audio device is separate. [davidjo/snd_hda_macbookpro](https://github.com/davidjo/snd_hda_macbookpro), commit `1931615`, restored the internal audio on this unit. Use the exact source matching the running kernel and the driver's documented procedure. The following package revision was available during the run:

```bash
sudo apt install linux-source-7.0.0=7.0.0-44.44
cd ~/mac-t1
git clone https://github.com/davidjo/snd_hda_macbookpro
cd snd_hda_macbookpro
git checkout 1931615
./install.cirrus.driver.sh -k "$(uname -r)" --dkms
make -j4 KERNELRELEASE="$(uname -r)"
```

The source archive was available through `/usr/src/linux-source-7.0.0.tar.bz2`. Inspect the script and patch output (some hunks applied with offsets/fuzz in this run), and verify module vermagic before installation. The manual DKMS registration was:

```bash
# Stop if this destination already exists; inspect rather than merge.
sudo cp -a . /usr/src/snd_hda_macbookpro-0.1
sudo chown -R root:root /usr/src/snd_hda_macbookpro-0.1
sudo dkms add -m snd_hda_macbookpro -v 0.1
sudo dkms build -m snd_hda_macbookpro -v 0.1 -k "$(uname -r)"
sudo dkms install -m snd_hda_macbookpro -v 0.1 -k "$(uname -r)"
sudo update-initramfs -u -k "$(uname -r)"
```

The ownership correction is a recommended improvement, not a recorded command from the original run. Reboot; test speakers at low volume first, then record and play a short microphone sample (`pw-record /tmp/mic-test.wav`, Ctrl+C, `pw-play /tmp/mic-test.wav`). Both worked. The audio module was installed only for `7.0.0-44-generic`; the alternate kernel `7.0.0-38-generic` retained its stock driver. Future DKMS builds and matching kernel sources need validation. Keep the fallback kernel. Do not remove the old kernel until a new one has been tested.

## 5. Touch ID: machine data and fingerprint packages

Start the automatic import and inspect the status (never publish the file contents):

```bash
sudo systemctl start t1bridge-import.service
sudo systemctl status t1bridge-import.service --no-pager
sudo ls -lh /var/lib/t1bridge/machine-data/
sudo t1bridge status
```

Import completed successfully and produced a root-only `calibration.fscl` (57 KB). The initial `keybag: not-enrolled` was expected. Do not start the existing-keybag relay manually before enrollment.

The following source versions matched the installed Ubuntu libraries at the time:

```bash
cd ~/mac-t1/t1bridge-ubuntu
export LIBFPRINT_VERSION='1:1.95.1+tod1-0ubuntu2'
export FPRINTD_VERSION='1.94.5-4'
sudo apt install devscripts dpkg-dev
./build-fprint.sh --fetch-only
sudo apt -o Acquire::ForceIPv4=true -o Acquire::Retries=5 build-dep \
  ./out/fprint/src/libfprint-*/ ./out/fprint/src/fprintd-*/
DEB_BUILD_OPTIONS=parallel=4 ./build-fprint.sh
```

Use the installed versions, not these historical versions, if reproducing against a different repository snapshot. Review the port patches: they change authentication-related software. The original script defaults to skipping package tests; a successful build is not a security audit. Its fetch step deletes and recreates its source directory. A stalled Launchpad `curl -fsSLO` download was observed; the local fix was to add IPv4, a connect timeout, a per-attempt timeout, retries and visible progress. In the script revision with that exact pattern:

```bash
cp build-fprint.sh build-fprint.sh.bak
sed -i 's/curl -fsSLO/curl -4 --connect-timeout 15 --max-time 120 --retry 5 --retry-delay 3 -fLO/g' build-fprint.sh
```

Inspect the diff; the timeout may be too short for slow networks. The build subsequently completed, producing ten DEBs. Only six installed-package counterparts were needed.

### Source authenticity and backup

`dpkg-source` reported an unavailable signer key. Instead of disabling signature checking, enable `deb-src` alongside `deb` in Ubuntu's existing deb822 source stanzas (back up the configuration), run a successful authenticated `sudo apt update`, and compare the exact-version `Checksums-Sha256` from `apt-cache showsrc libfprint` and `apt-cache showsrc fprintd` with `sha256sum out/fprint/src/dl-{libfprint,fprintd}/*`. All six source files matched, as recorded in [source-checksums.sha256](source-checksums.sha256). This verifies the original source archives against the repository metadata, not the trustworthiness of the third-party patches or the resulting binary.

Back up the exact installed packages before installing replacements:

```bash
mkdir -p ~/respaldo-mac/fprint-original
cd ~/respaldo-mac/fprint-original
for p in libfprint-2-2 libfprint-2-tod1 fprintd libpam-fprintd gir1.2-fprint-2.0 libfprint-2-dev; do
  v=$(dpkg-query -W -f='${Version}' "$p" 2>/dev/null)
  [ -z "$v" ] || apt-get -o Acquire::ForceIPv4=true download "$p=$v"
done
```

All six original packages were saved (532 KB total). Check `sudo grep -n pam_fprintd /etc/pam.d/common-auth`; there should be no active entry for this report's intended configuration. Simulate installation first:

```bash
cd ~/mac-t1/t1bridge-ubuntu
sudo apt install --simulate --no-remove \
 ./out/fprint/libfprint-2-2_*_amd64.deb \
 ./out/fprint/libfprint-2-tod1_*_amd64.deb \
 ./out/fprint/fprintd_*_amd64.deb \
 ./out/fprint/libpam-fprintd_*_amd64.deb \
 ./out/fprint/gir1.2-fprint-2.0_*_amd64.deb \
 ./out/fprint/libfprint-2-dev_*_amd64.deb
```

Only if the simulation is correct and the six matching packages are selected, repeat without `--simulate`. No unrelated removals should be accepted. APT warned that `_apt` could not access the local DEBs and root read them instead; this was not a fatal error. Avoid widening home-directory permissions. Verify versions with `dpkg -l | grep -E 'libfprint|fprintd|gir1.2-fprint'`.

```bash
sudo systemctl enable --now t1-touchid-auth.socket t1bridge-fingerprint.socket
sudo systemctl restart fprintd.service
sudo t1bridge status
sudo grep -n pam_fprintd /etc/pam.d/common-auth
```

`broker: ready` appeared and `fprintd-list` found one Apple Touch ID device. Remote SSH received a Polkit permission denial; the local KDE session permitted authorization.

### Enrollment failure and successful retry

From a local KDE Konsole, as the normal user:

```bash
fprintd-enroll -f right-index-finger
```

First enrollment returned an unknown error after authorization. Relevant log:

```text
t1bridge keybag: prepare device keybag failed
Device reported an error during enroll: fingerprint operation failed
```

`keybag: not-enrolled`, `broker: ready` remained. The existing-keybag service skipped its start condition because `keybag.state` was absent. The socket-activated broker exited normally after its idle timeout. No firmware or calibration was erased. The successful intervention was:

```bash
sudo systemctl restart t1-touchid-auth.service
sudo systemctl restart fprintd.service
```

One new local enrollment attempt then captured samples and completed (more than ten touches in this case). Lift and reposition the finger until `enroll-completed`. The right index was enrolled but gave `verify-no-match`; another finger succeeded:

```bash
fprintd-enroll -f left-index-finger
fprintd-list "$USER"
fprintd-verify -f left-index-finger
```

Observed result: `verify-match`. The restart is a successful workaround on this unit, not proof of the underlying failure mechanism. If it fails again, inspect the journal and upstream documentation; do not repeatedly reset the Secure Enclave or delete state. `xart-admission: diagnostics unavailable` remained present without blocking the successful test. The host's UFW was inactive; no firewall was disabled for this procedure. A host with an active firewall should follow upstream scoped private-link guidance, not disable its firewall.

## 6. Final validation

After a full shutdown/power-on, SSH, Wi-Fi, and audio worked. Local `fprintd-verify -f left-index-finger` returned a positive match again. Recorded status:

```text
usb-configuration: selected
drm: ready
ncm: ready
xart: ready
xart-admission: diagnostics unavailable
keybag: ready
broker: ready
touchbar: ready
```

`systemd-analyze`: kernel 1.980 s + userspace 11.170 s = 13.150 s; graphical target reached after 10.055 s in userspace. This does not measure all firmware/bootloader time. `t1bridge-keybag.service` 3.938 s, `t1-ncm-ready@eth0.service` 2.006 s, `NetworkManager-wait-online.service` 1.574 s. Services overlap; do not sum the blame table.

No PAM integration was performed. The laptop is used for entertainment and no further authentication integration is needed. The reader can be managed and tested with fprintd without changing system login.

## 7. Maintenance and rollback notes (not tested)

Keep EFI backups encrypted and off-device, the original DEBs, a fallback kernel and password access. Check DKMS and T1Bridge before and after kernel upgrades. For fingerprint rollback, first simulate `sudo apt install --simulate --allow-downgrades --no-remove ~/respaldo-mac/fprint-original/*.deb`; stop if unexpected dependencies are proposed. If correct, stop fingerprint consumers, disable the two T1 fingerprint sockets, and install the saved matched package set without `--simulate`. Review PAM afterwards. This does not erase enrolled device state; do not remove it casually. Restoring audio or udev changes requires checking the exact installed package and original files; no destructive one-shot rollback script is supplied.

[collect-versions.sh](collect-versions.sh) is a read-only helper for collecting missing Git revisions and version data. Run it on the actual machine, review the output, and fill in the publication metadata. No raw hardware IDs beyond model information or private state files are requested.

## Credits and upstream references

- [niconistal/t1-revive](https://github.com/niconistal/t1-revive): Linux-side T1 firmware recovery and machine-specific EFI regeneration.
- [standardagents/t1bridge](https://github.com/standardagents/t1bridge): Apple T1 hardware services and fingerprint stack; [setup documentation](https://github.com/standardagents/t1bridge/blob/main/docs/setup.md).
- [nonderbe/t1bridge-ubuntu](https://github.com/nonderbe/t1bridge-ubuntu): community Ubuntu packaging and libfprint/fprintd integration; [Ubuntu port report](https://github.com/standardagents/t1bridge/issues/62).
- [davidjo/snd_hda_macbookpro](https://github.com/davidjo/snd_hda_macbookpro): CS8409 audio driver.

The work described here is integration and hardware validation, not authorship of these drivers. Upstream documentation was consulted on 2026-12-01; exact local repository revisions still need recording. The original projects retain their own licenses. No Apple firmware, patches from upstream repositories or binaries are redistributed here.
