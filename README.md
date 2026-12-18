# Bigscreen TV for an ASUS A416EP

An unofficial Arch Linux x86-64 live USB with KDE Plasma Bigscreen, Plasma Desktop, Firefox, Chromium, Kodi and VLC. Boot the USB to try the TV. Installation is a separate, destructive operation on the ASUS.

[Builds and downloads](https://github.com/mickeyhcm/chatgpt/actions/workflows/build-iso.yml) · [KDE Bigscreen](https://plasma-bigscreen.org/) · [Archiso](https://archlinux.org/packages/extra/any/archiso/)

## 1. Prepare the USB on Windows

1. Sign in to GitHub and open the latest **successful** run. Download **bigscreen-tv-iso** from Artifacts within three days. The separate **boot-evidence** artifact contains VM screenshots and logs. Failed tests block ISO publication.
2. Extract the ZIP to a local folder on the PC. Keep the files off the target USB. Back up everything on the USB. Disconnect other external drives to make selection easier.
3. Compare the ISO hash with the run summary. From PowerShell in the extracted folder, run `Get-FileHash .\*.iso -Algorithm SHA256`. Stop on a mismatch. The checksum file detects corruption. Trust also depends on the repository and build environment.
4. Download [Rufus](https://rufus.ie/en/) from its publisher. Select the USB by **model and capacity**, select the extracted ISO, click **Start** and choose **DD Image** if offered. Rufus erases every partition on the selected device. Wait for completion, reject any Windows request to format the new partitions, then safely eject.

The optional `Prepare-USB.ps1` helper runs beside the extracted ISO and SHA256SUMS on Windows 10 or 11 x64. Run `.\Prepare-USB.ps1` in PowerShell if permitted by local policy. It checks F by default, downloads a specific Rufus portable release, verifies the executable hash and publisher and opens it with the ISO selected. You still choose the device in Rufus. Use `-Letter G` if the drive moved to G or `-CheckOnly` to verify just the ISO. If script execution is restricted, follow the manual steps above.

## 2. Test on the ASUS before installing

Use the ASUS UEFI boot menu to select the USB. This image requires x86-64 UEFI with Secure Boot off. A keyboard is useful during setup. Booting the USB starts a temporary TV session. Live changes are discarded on restart.

Test the panel, HDMI output and sound, keyboard, Wi-Fi, Bluetooth and the controller you plan to use. Open actual streams on your TV. Web launchers link to official services. Accounts, rights and DRM vary by provider. Sign out or power down after testing. Browser profiles from the live session are excluded from the installation.

If the screen is blank, the login screen loops or an essential device fails, stop and keep FydeOS. A virtual machine does not test the physical Intel or NVIDIA hardware, audio routing or the TV remote.

## 3. Optional offline installation on the ASUS only

**This permanently erases FydeOS and every partition on the chosen internal SSD.** Prepare and verify a separate backup first. Connect AC power. Leave the boot USB connected throughout installation.

1. From the running live TV, press **Ctrl+Alt+F3**. On some laptop keyboards also hold Fn. Type `install`. A SHA-512 check reads the compressed system before the disk selection.
2. Compare the drive model, serial number, size and path with the intended internal NVMe. The installer accepts a 250–260 GB non-removable NVMe only. It rejects the live source, mounted partitions, active mappings and read-only devices. A different PC could have a similar SSD, so verify the machine and serial yourself.
3. Enter the full path from the list, confirm your backup, and set the separate **tvadmin** password. The final confirmation includes the drive path. Any mismatch cancels before erasure. Never interrupt installation after confirming.
4. Wait for **Installation complete**, shut down, remove the USB and boot the ASUS. The installer uses GPT, a 1 GiB EFI partition, systemd-boot and an unencrypted ext4 root partition. It restores a clean image, builds a fresh initramfs, initialises package keys and sets Australian English and Melbourne time.

## 4. Everyday use

- Startup signs into **tv** automatically. Anyone near the TV can access saved streaming sessions. The TV user has no sudo rights. This is a home TV launcher, not an access-controlled public terminal.
- For desktop administration, log out, select **Plasma** at the login screen and sign in as **tvadmin**. Reboot for Bigscreen. If the TV session fails, switch to Ctrl+Alt+F3 on the installed system, log in as tvadmin, run `sudo mv /etc/sddm.conf.d/10-tv.conf /root/10-tv.conf` and reboot to disable auto-login. Move the file back to restore TV startup.
- As tvadmin, use `sudo pacman -Syu` for full upgrades. The image includes NetworkManager, Bluetooth, PipeWire, WirePlumber, firmware, Intel graphics support and UFW with inbound traffic denied by default. It does not force-disable the second GPU or start an SSH server.

## Build and verification

The workflow runs on pushes to the build files on `bigscreen-tv` and by manual dispatch. It uses a privileged Arch container on an ephemeral GitHub-hosted Ubuntu runner. Run reviewed code only. Arch packages change over time. Each download contains the actual package list, builder digest and ISO SHA-256.

The QEMU test attaches the ISO and a newly generated 256 GB sparse virtual NVMe, without a network interface or physical drives. It checks the TV session and services, takes a screenshot, uses the interactive installer with a random temporary VM password and boots the installed disk without the ISO. Review both screenshots for visible rendering problems. Neither the password nor the test disk is published. The test does not certify the physical laptop or individual streaming services.
