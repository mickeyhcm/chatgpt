#!/usr/bin/env bash
# Interactive only. There are no automatic, test, or force modes.
set -Eeuo pipefail
export LC_ALL=C.UTF-8
die() { echo "Stopped. $*" >&2; exit 1; }
report() {
    # Only emit progress flags, never user input. The test guest has this exact DMI name.
    if [[ $(cat /sys/class/dmi/id/product_name 2>/dev/null || :) == BigscreenCI && -c /dev/ttyS0 ]]; then
        printf 'BTV %s\n' "$1" > /dev/ttyS0
    fi
}
ask() {
    local reply
    printf '%s\n' "$1"
    report "$2"
    read -r reply
    [[ $reply == "$3" ]] || die 'Cancelled before erasure.'
}
valid_target() {
    local dev=$1 transport=$2 type=$3 size=$4 flags=$5
    [[ $dev =~ ^/dev/nvme[0-9]+n[0-9]+$ && $transport == nvme && $type == disk &&
       $size =~ ^[0-9]+$ && $flags == '00' ]] &&
       (( size >= 250000000000 && size <= 260000000000 ))
}
check_disk() {
    local nodes mounts dev type transport size flags src ancestry
    [[ -b $disk && ! -L $disk ]] || die 'Use an actual whole NVMe disk name.'
    transport=$(lsblk -dnro TRAN "$disk")
    type=$(lsblk -dnro TYPE "$disk")
    size=$(blockdev --getsize64 "$disk")
    flags=$(lsblk -dnro RM,RO "$disk" | tr -d ' ')
    valid_target "$disk" "$transport" "$type" "$size" "$flags" || die 'Expected a writable, internal 256 GB NVMe.'
    [[ ! -e /sys/class/block/${disk##*/}/device/usb ]] || die 'External storage rejected.'
    [[ $(readlink -f "/sys/class/block/${disk##*/}") != */usb* ]] || die 'USB rejected.'
    src=$(findmnt -nro SOURCE --mountpoint /run/archiso/bootmnt)
    [[ -b $src ]] || die 'Cannot identify the live media.'
    ancestry=$(lsblk -snrpo NAME "$src")
    if grep -Fxq "$disk" <<< "$ancestry"; then die 'Live boot disk rejected.'; fi
    nodes=$(lsblk -nrpo NAME,TYPE "$disk")
    while read -r dev type; do
        [[ $type == disk || $type == part ]] || die "Active mapping on $dev."
        [[ -d /sys/class/block/${dev##*/}/holders ]] || die 'Missing kernel device information.'
        if compgen -G "/sys/class/block/${dev##*/}/holders/*" >/dev/null; then die "Busy device $dev."; fi
    done <<< "$nodes"
    mounts=$(lsblk -nrpo MOUNTPOINTS "$disk")
    [[ -z ${mounts//[[:space:]]/} ]] || die 'Unmount all partitions and disable active swap on that drive.'
}
partition_disk() {
    sgdisk --zap-all "$1"
    sgdisk --clear --new=1:0:+1G --typecode=1:ef00 --change-name=1:EFI \
        --new=2:0:0 --typecode=2:8300 --change-name=2:BIGSCREEN "$1"
    sgdisk --verify "$1"
}
main() {
    [[ $EUID == 0 && $(tty) == /dev/tty3 && -d /sys/firmware/efi ]] || die 'Boot the USB in UEFI mode and use Ctrl+Alt+F3.'
    local base=/run/archiso/bootmnt/arch/x86_64
    local image=$base/airootfs.sfs first second identity esp root uuid sys
    local -a kernels
    echo 'Bigscreen TV | ASUS A416EP | Offline installation'
    echo 'This replaces FydeOS and ALL partitions on the internal drive. No changes have been made.'
    echo 'Return to TV with Ctrl+Alt+F1. Any incorrect confirmation cancels.'
    ask 'Type install to begin checks.' READY install
    [[ $(fgconsole) == 3 ]] || die 'Use the local installer console.'
    for cmd in arch-chroot sgdisk partprobe udevadm mkfs.fat mkfs.ext4 mount umount genfstab unsquashfs sha512sum lsblk blkid blockdev; do
        command -v "$cmd" >/dev/null || die "Missing $cmd."
    done
    [[ -s $image && -s $base/airootfs.sha512 ]] || die 'Missing live image or digest.'
    echo 'Checking the complete USB image before changing the disk...'
    (cd "$base" && sha512sum --check --strict airootfs.sha512)
    unsquashfs -s "$image" >/dev/null
    lsblk -o NAME,TRAN,SIZE,MODEL,SERIAL,TYPE,MOUNTPOINTS
    echo 'Enter the complete target path, for example /dev/nvme0n1.'
    report TARGET
    read -r disk
    [[ $disk =~ ^/dev/nvme[0-9]+n[0-9]+$ ]] || die 'Cancelled. Whole NVMe path required.'
    check_disk
    identity=$(lsblk -dnro MAJ:MIN,SERIAL,MODEL,SIZE "$disk")
    lsblk -d -o NAME,MODEL,SERIAL,SIZE "$disk"
    ask 'Only proceed with a verified backup. Type backed up to confirm.' BACKUP 'backed up'
    echo 'Set a password for the desktop administrator tvadmin (12+ characters).'
    report PASSWORD
    IFS= read -rs first
    echo 'Repeat password.'
    report REPEAT
    IFS= read -rs second
    [[ $first == "$second" && ${#first} -ge 12 && $first != *:* ]] || die 'Mismatch, short password or colon in password.'
    unset second
    ask "FINAL WARNING. Everything on $disk will be lost. Type erase $disk to continue." ERASE "erase $disk"
    check_disk
    [[ $(fgconsole) == 3 && $(lsblk -dnro MAJ:MIN,SERIAL,MODEL,SIZE "$disk") == "$identity" ]] || die 'Console or drive changed.'
    dest=$(mktemp -d /run/bigscreen-install.XXXXXXXX)
    trap 'if mountpoint -q "$dest"; then umount -R "$dest"; fi; rmdir "$dest"' EXIT
    esp=${disk}p1
    root=${disk}p2
    partition_disk "$disk"
    partprobe "$disk"
    udevadm settle
    for node in "$esp" "$root"; do
        [[ -b $node && $(lsblk -dnro PKNAME "$node") == "${disk##*/}" ]] || die 'Partition setup failed.'
    done
    mkfs.fat -F32 -n BIGEFI "$esp"
    mkfs.ext4 -F -L BIGROOT "$root"
    mount "$root" "$dest"
    echo 'Installing the same system that started from USB...'
    unsquashfs -no-progress -strict-errors -force -d "$dest" "$image"
    mkdir -p "$dest/boot"
    mount -o umask=0077 "$esp" "$dest/boot"
    sys=$dest/etc/systemd/system
    rm -f "$sys"/{autovt,getty}@tty3.service "$sys"/{,multi-user.target.wants/}bigscreen-install.service \
        "$dest/etc/systemd/system-generators/systemd-gpt-auto-generator" "$dest/etc/mkinitcpio.conf.d/archiso.conf" \
        "$dest/usr/local/lib/bigscreen/install.sh" "$dest/usr/local/share/applications/bigscreen-install.desktop" \
        "$dest/etc/pacman.d/hooks/98-bigscreen.hook" "$dest/version"
    # The hardware test reporter stays only on the disposable virtual disk.
    if [[ $(cat /sys/class/dmi/id/product_name 2>/dev/null || :) != BigscreenCI ]]; then
        rm -f "$sys"/{,multi-user.target.wants/}bigscreen-probe.service "$dest/usr/local/lib/bigscreen/probe.sh"
    fi
    genfstab -U "$dest" > "$dest/etc/fstab"
    uuid=$(blkid -s UUID -o value "$root")
    [[ -n $uuid ]] || die "Missing root UUID."
    grep -Fq "UUID=$uuid" "$dest/etc/fstab" || die 'Failed to create fstab.'
    # shellcheck disable=SC2016
    printf 'Server = https://geo.mirror.pkgbuild.com/$repo/os/$arch\n' > "$dest/etc/pacman.d/mirrorlist"
    sed -i -e 's/^#en_AU.UTF-8 UTF-8/en_AU.UTF-8 UTF-8/' -e 's/^#en_US.UTF-8 UTF-8/en_US.UTF-8 UTF-8/' "$dest/etc/locale.gen"
    arch-chroot "$dest" locale-gen
    printf 'LANG=en_AU.UTF-8\n' > "$dest/etc/locale.conf"
    arch-chroot "$dest" useradd -m -G wheel -s /bin/bash tvadmin
    printf 'tvadmin:%s\n' "$first" | arch-chroot "$dest" chpasswd
    unset first
    install -d -m 0750 "$dest/etc/sudoers.d"
    printf 'tvadmin ALL=(ALL:ALL) ALL\n' > "$dest/etc/sudoers.d/20-tvadmin"
    chmod 0440 "$dest/etc/sudoers.d/20-tvadmin"
    arch-chroot "$dest" visudo -c
    arch-chroot "$dest" pacman-key --init
    arch-chroot "$dest" pacman-key --populate archlinux
    arch-chroot "$dest" systemctl enable fstrim.timer
    kernels=("$dest"/usr/lib/modules/*/vmlinuz)
    [[ ${#kernels[@]} == 1 && -s ${kernels[0]} ]] || die 'Expected one kernel.'
    install -m 0644 "${kernels[0]}" "$dest/boot/vmlinuz-linux"
    arch-chroot "$dest" mkinitcpio -P
    arch-chroot "$dest" bootctl --esp-path=/boot install || arch-chroot "$dest" bootctl --esp-path=/boot --no-variables install
    printf 'default bigscreen.conf\ntimeout 3\neditor no\n' > "$dest/boot/loader/loader.conf"
    cat > "$dest/boot/loader/entries/bigscreen.conf" <<ENTRY
title Bigscreen TV
linux /vmlinuz-linux
initrd /initramfs-linux.img
options root=UUID=$uuid rw quiet
ENTRY
    for file in EFI/BOOT/BOOTX64.EFI initramfs-linux.img vmlinuz-linux loader/entries/bigscreen.conf; do
        [[ -s $dest/boot/$file ]] || die "Missing $file."
    done
    sync
    umount -R "$dest"
    echo 'Installation complete. Shut down, remove the USB and start the laptop. Log out for Plasma Desktop as tvadmin.'
    report INSTALLED
}
if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
    trap 'echo "Installation interrupted at line $LINENO. Check the error above before retrying." >&2; report FAILED' ERR
    main
fi
