#!/usr/bin/env bash
# Output-only diagnostic, gated to a QEMU test model. No guest control channel.
set -u
[[ $(cat /sys/class/dmi/id/product_name) == BigscreenCI && -c /dev/ttyS0 ]] || exit 0
exec > /dev/ttyS0 2>&1
mode=LIVE
if ! grep -qw 'archisobasedir=arch' /proc/cmdline; then mode=DISK; fi
echo "BTV $mode SYSTEMD"
check() {
    local ok=yes sock pid
    pid=$(pgrep -u 1000 -x plasmashell | head -n 1)
    if [[ -z $pid ]]; then echo 'No running plasmashell'; return 1; fi
    sock=$(find /run/user/1000 -maxdepth 1 -type s -name 'wayland-*' -print -quit)
    [[ -n $sock ]] || { echo 'No Wayland socket'; ok=no; }
    pgrep -u 1000 -f '(^|/)kwin_wayland( |$)' >/dev/null || { echo 'No compositor'; ok=no; }
    if ! grep -zFxq PLASMA_DEFAULT_SHELL=org.kde.plasma.bigscreen "/proc/$pid/environ" &&
       ! pgrep -u 1000 -f '/usr/bin/plasma-bigscreen-wayland' >/dev/null; then
        echo 'Missing Bigscreen session'; ok=no
    fi
    for unit in NetworkManager ufw; do
        systemctl is-active --quiet "$unit" || { echo "$unit inactive"; ok=no; }
    done
    [[ $ok == yes ]] || return 1
    shell_pid=$pid
}
diagnose() {
    echo 'TV processes and display'
    pgrep -u 1000 -l 'kwin|plasma|bigscreen' | sort -u
    ls -l /run/user/1000/wayland* 2>/dev/null
    for p in $(pgrep -u 1000 -x plasmashell); do
        tr '\0' '\n' < "/proc/$p/environ" | grep -E '^(PLASMA_DEFAULT_SHELL|WAYLAND_DISPLAY|PLASMA_PLATFORM|XDG_SESSION_TYPE)='
    done
    systemctl --no-pager show -p ActiveState -p Id -p SubState NetworkManager.service ufw.service
    ufw status | head -3
}
for ((i=0; i<65; i++)); do
    if check; then
        first=$shell_pid
        sleep 12
        if check && [[ $first == "$shell_pid" ]]; then
            diagnose
            if [[ $mode == DISK ]]; then
                if [[ -e /usr/local/lib/bigscreen/install.sh || $(findmnt -no FSTYPE /) != ext4 ]] ||
                   ! id tvadmin >/dev/null || ! mountpoint -q /boot; then
                    echo 'BTV FAILED'; exit 1
                fi
            fi
            echo "BTV $mode BIGSCREEN"
            exit 0
        fi
    fi
    sleep 2
done
systemctl --failed --no-pager
journalctl -b --no-pager -n 12 -u sddm -u ufw
diagnose
echo 'BTV FAILED'
exit 1
