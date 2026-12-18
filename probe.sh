#!/usr/bin/env bash
# Output-only diagnostic, gated to a QEMU test model. No guest control channel.
set -eu
[[ $(cat /sys/class/dmi/id/product_name) == BigscreenCI && -c /dev/ttyS0 ]] || exit 0
exec > /dev/ttyS0 2>&1
mode=LIVE
if ! grep -qw 'archisobasedir=arch' /proc/cmdline; then mode=DISK; fi
echo "BTV $mode SYSTEMD"
for ((i=0; i<240; i++)); do
    pid=$(pgrep -u tv -x plasmashell | head -n 1 || :)
    if [[ -n $pid && -S /run/user/1000/wayland-0 ]] && pgrep -u tv -x kwin_wayland >/dev/null &&
        grep -zFxq PLASMA_DEFAULT_SHELL=org.kde.plasma.bigscreen "/proc/$pid/environ" &&
        systemctl is-active --quiet NetworkManager && systemctl is-active --quiet ufw; then
        sleep 12
        if [[ -d /proc/$pid && -S /run/user/1000/wayland-0 ]]; then
            if [[ $mode == DISK ]]; then
                [[ ! -e /usr/local/lib/bigscreen/install.sh && $(findmnt -no FSTYPE /) == ext4 ]]
                id tvadmin >/dev/null
                mountpoint -q /boot
            fi
            echo "BTV $mode BIGSCREEN"
            exit 0
        fi
    fi
    sleep 2
done
systemctl --failed --no-pager
journalctl -b --no-pager -n 60 -u sddm -u NetworkManager -u ufw
echo 'BTV FAILED'
exit 1
