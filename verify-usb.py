"""Exercise the published image as read-only USB storage with no internal disk."""
import os
from pathlib import Path
import shutil
import subprocess
import time
from PIL import Image

iso, = Path('out').glob('*.iso')
if not iso.is_file() or iso.is_symlink():
    raise RuntimeError('Expected a single regular ISO')
shutil.copyfile('/usr/share/OVMF/OVMF_VARS_4M.fd', 'vars.fd')
log = Path('evidence/USB.log')
log.write_text('')
fast = os.access('/dev/kvm', os.R_OK | os.W_OK)
args = ['qemu-system-x86_64', '-machine', 'q35', '-smp', '2', '-m', '4096',
        '-accel', 'kvm' if fast else 'tcg,thread=multi', '-cpu', 'host' if fast else 'max',
        '-display', 'none', '-vga', 'virtio', '-nic', 'none', '-no-reboot',
        '-smbios', 'type=1,product=BigscreenCI',
        '-drive', 'if=pflash,unit=0,format=raw,readonly=on,file=/usr/share/OVMF/OVMF_CODE_4M.fd',
        '-drive', 'if=pflash,unit=1,format=raw,file=vars.fd',
        '-device', 'qemu-xhci,id=xhci',
        '-drive', f'if=none,media=disk,format=raw,readonly=on,id=stick,file={iso}',
        '-device', 'usb-storage,drive=stick,bus=xhci.0,removable=on,bootindex=1',
        '-serial', f'file:{log}', '-monitor', 'stdio']
qemu = subprocess.Popen(args, stdin=subprocess.PIPE, stdout=subprocess.DEVNULL)
try:
    for _ in range(420):
        text = log.read_text(errors='replace')
        if 'BTV LIVE BIGSCREEN' in text or 'BTV FAILED' in text or qemu.poll() is not None:
            break
        time.sleep(1)
    qemu.stdin.write(b'screendump screen.ppm\nquit\n')
    qemu.stdin.flush()
    if qemu.wait(timeout=30) != 0:
        raise RuntimeError('QEMU exited with a failure')
    with Image.open('screen.ppm') as frame:
        frame.save('evidence/USB.png')
        if len(set(frame.convert('L').getdata())) < 12:
            raise RuntimeError('Blank display')
    if not all(flag in text for flag in ['BTV LIVE BIGSCREEN', 'BTV READY', 'Status: active']):
        raise RuntimeError(text[-1800:])
    print('Verified UEFI boot from USB, Bigscreen, installer prompt and active firewall.')
finally:
    if qemu.poll() is None:
        qemu.terminate()
        qemu.wait(timeout=20)
