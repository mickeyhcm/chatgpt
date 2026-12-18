#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
export LC_ALL=C.UTF-8
# The optional profile-only mode is for tests. It never installs packages or mounts devices.
if [[ ${1:-} == --profile-only ]]; then
    stage=$2
    template=$3
else
    [[ $EUID == 0 && $(uname -m) == x86_64 ]] || exit 1
    stage=$(mktemp -d /var/tmp/bigscreen.XXXXXXXX)
    template=/usr/share/archiso/configs/releng
fi
p=$stage/profile
r=$p/airootfs
s=$r/etc/systemd/system
mkdir -p "$stage"
mkdir "$p"
mkdir -p "$p/efiboot/loader/entries" "$r"/{etc/{sddm.conf.d,mkinitcpio.conf.d,systemd/system-generators},usr/local/{share/applications,lib/bigscreen}} "$s/multi-user.target.wants"
cp packages.x86_64 "$p/"
cp "$template/pacman.conf" "$p/"
cat > "$p/profiledef.sh" <<'PROFILE'
iso_name="Bigscreen-TV"
iso_label="BIGSCREEN"
iso_publisher="Bigscreen TV personal build"
iso_application="Bigscreen TV live and offline installer"
iso_version="$(date -u +%Y.%m.%d)"
install_dir="arch"
bootmodes=('uefi.systemd-boot')
pacman_conf="pacman.conf"
airootfs_image_type="squashfs"
airootfs_image_tool_options=('-comp' 'zstd' '-Xcompression-level' '9' '-b' '1M')
file_permissions=(
  ["/etc/shadow"]="0:0:400"
  ["/etc/gshadow"]="0:0:400"
)
PROFILE
printf 'default bigscreen.conf\ntimeout 4\neditor no\n' > "$p/efiboot/loader/loader.conf"
cat > "$p/efiboot/loader/entries/bigscreen.conf" <<'EFI'
title Bigscreen TV Live (test before installing)
linux /%INSTALL_DIR%/boot/%ARCH%/vmlinuz-linux
initrd /%INSTALL_DIR%/boot/%ARCH%/initramfs-linux.img
options archisobasedir=%INSTALL_DIR% archisosearchuuid=%ARCHISO_UUID% %KERNEL_PARAMS% copytoram=n cow_spacesize=50% quiet
EFI
cat > "$r/etc/mkinitcpio.conf.d/archiso.conf" <<'INIT'
HOOKS=(base udev microcode modconf archiso block filesystems keyboard)
COMPRESSION="zstd"
INIT
# Keep systemd from auto-mounting internal GPT partitions on the live system.
ln -s /dev/null "$r/etc/systemd/system-generators/systemd-gpt-auto-generator"
printf 'root:x:0:0::/root:/usr/bin/bash\ntv:x:1000:1000:TV:/home/tv:/usr/bin/bash\n' > "$r/etc/passwd"
printf 'root:x:0:root\ntv:x:1000:\n' > "$r/etc/group"
printf 'root:*:19000::::::\ntv:!:19000::::::\n' > "$r/etc/shadow"
printf 'root:::root\ntv:!::\n' > "$r/etc/gshadow"
printf 'bigscreen-tv\n' > "$r/etc/hostname"
printf 'LANG=C.UTF-8\n' > "$r/etc/locale.conf"
ln -s /usr/share/zoneinfo/Australia/Melbourne "$r/etc/localtime"
cat > "$r/etc/sddm.conf.d/10-tv.conf" <<'SDDM'
[Autologin]
User=tv
Session=plasma-bigscreen-wayland.desktop
Relogin=false
SDDM
ln -s /usr/lib/systemd/system/sddm.service "$s/display-manager.service"
for unit in NetworkManager bluetooth ufw; do
    ln -s "/usr/lib/systemd/system/$unit.service" "$s/multi-user.target.wants/$unit.service"
done
# Configure UFW without touching the build host's firewall or copying its keys.
mkdir -p "$r/etc/pacman.d/hooks"
cat > "$r/etc/pacman.d/hooks/98-bigscreen.hook" <<'HOOK'
[Trigger]
Type = Package
Operation = Install
Target = ufw
[Action]
Description = Enabling inbound firewall for Bigscreen
When = PostTransaction
Exec = /usr/bin/sed -i s/^ENABLED=no/ENABLED=yes/ /etc/ufw/ufw.conf
HOOK
# Only the physical live console on VT3 offers the installer, never a network service.
for target in autovt getty; do ln -s /dev/null "$s/$target@tty3.service"; done
cp install.sh probe.sh "$r/usr/local/lib/bigscreen/"
cat > "$s/bigscreen-install.service" <<'SERVICE'
[Unit]
Description=Manual Bigscreen installer on Ctrl+Alt+F3
ConditionKernelCommandLine=archisobasedir
After=systemd-user-sessions.service
[Service]
ExecStart=/usr/bin/bash /usr/local/lib/bigscreen/install.sh
StandardInput=tty
StandardOutput=tty
StandardError=tty
TTYPath=/dev/tty3
TTYReset=yes
TTYVHangup=yes
Restart=on-failure
RestartSec=5
SERVICE
cat > "$s/bigscreen-probe.service" <<'SERVICE'
[Unit]
Description=Report graphical boot status on the CI guest serial port
ConditionVirtualization=vm
After=display-manager.service
[Service]
ExecStart=/usr/bin/bash /usr/local/lib/bigscreen/probe.sh
SERVICE
for name in install probe; do
    ln -s "../bigscreen-$name.service" "$s/multi-user.target.wants/bigscreen-$name.service"
done
apps=$r/usr/local/share/applications
cat > "$apps/bigscreen-install.desktop" <<'DESKTOP'
[Desktop Entry]
Type=Application
Name=Install Bigscreen TV
Icon=drive-harddisk
Exec=kdialog --msgbox "Back up FydeOS first. Press Ctrl+Alt+F3 for the offline installer. Use Ctrl+Alt+F1 to return to TV."
Categories=System;
DESKTOP
icons=$r/usr/local/share/icons/hicolor/scalable/apps
mkdir -p "$icons"
while IFS='|' read -r id name url colour label; do
    cat > "$icons/tv-$id.svg" <<ICON
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 128 128" width="128" height="128">
 <rect x="4" y="4" width="120" height="120" rx="26" fill="#$colour"/>
 <text x="64" y="77" fill="white" font-size="35" font-family="DejaVu Sans" font-weight="bold" text-anchor="middle">$label</text>
</svg>
ICON
    cat > "$apps/tv-$id.desktop" <<DESKTOP
[Desktop Entry]
Type=Application
Name=$name
Icon=/usr/local/share/icons/hicolor/scalable/apps/tv-$id.svg
Exec=firefox --new-window $url
Categories=AudioVideo;
DESKTOP
done <<'APPS'
abc|ABC iview|https://iview.abc.net.au/|126691|ABC
sbs|SBS On Demand|https://www.sbs.com.au/ondemand/|502E86|SBS
seven|7plus|https://7plus.com.au/|C72F3D|7+
nine|9Now|https://www.9now.com.au/|1059BC|9
ten|10|https://10.com.au/|036B99|10
youtube|YouTube|https://www.youtube.com/|CA2526|YT
netflix|Netflix|https://www.netflix.com/|871925|N
prime|Prime Video|https://www.primevideo.com/|205482|PV
spotify|Spotify|https://open.spotify.com/|126B4C|♫
APPS
[[ ${1:-} != --profile-only ]] || exit 0
mkdir -p /out
mapfile -t packages < packages.x86_64
pacman -Sp --noconfirm --print-format '%n %v' "${packages[@]}" >/dev/null
mkarchiso -v -w "$stage/work" -o /out "$p"
tree=$stage/work/x86_64/airootfs
for file in usr/share/wayland-sessions/{plasma-bigscreen-wayland,plasma}.desktop usr/bin/{plasma-bigscreen-wayland,startplasma-wayland,sddm,kwin_wayland,sgdisk,unsquashfs,arch-chroot,bootctl} usr/lib/systemd/boot/efi/systemd-bootx64.efi etc/mkinitcpio.d/linux.preset; do
    [[ -s "$tree/$file" ]] || { echo "Missing $file"; exit 1; }
done
grep -qx ENABLED=yes "$tree/etc/ufw/ufw.conf"
grep -qx 'DEFAULT_INPUT_POLICY="DROP"' "$tree/etc/default/ufw"
[[ $(stat -c %u "$tree/home/tv") == 1000 ]]
cp "$stage/work/iso/arch/pkglist.x86_64.txt" /out/packages.txt
