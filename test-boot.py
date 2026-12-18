"""Boot the exact deliverable twice. Only generated local image files are attached."""
import json
import os
from pathlib import Path
import secrets
import shutil
import socket
import string
import subprocess
import tempfile
import time

from PIL import Image


class Guest:
    def __init__(self, tmp, disk, iso=None):
        self.tmp = tmp
        self.mode = 'LIVE' if iso else 'DISK'
        self.log = Path('evidence') / (self.mode + '.log')
        self.log.write_text('')
        self.sock = tmp / (self.mode + '.sock')
        kvm = os.access('/dev/kvm', os.R_OK | os.W_OK)
        print(self.mode, 'KVM' if kvm else 'software emulation', flush=True)
        args = ['qemu-system-x86_64', '-machine', 'q35',
                '-accel', 'kvm' if kvm else 'tcg,thread=multi',
                '-cpu', 'host' if kvm else 'max', '-smp', '2', '-m', '4096',
                '-display', 'none', '-vga', 'virtio', '-nic', 'none',
                '-smbios', 'type=1,product=BigscreenCI',
                '-drive', 'if=pflash,unit=0,format=raw,readonly=on,file=/usr/share/OVMF/OVMF_CODE_4M.fd',
                '-drive', f'if=pflash,unit=1,format=raw,file={tmp}/vars.fd',
                '-drive', f'if=none,format=qcow2,file={disk},id=target',
                '-device', 'nvme,drive=target,serial=TESTONLY256',
                '-serial', f'file:{self.log}', '-qmp', f'unix:{self.sock},server=on,wait=off',
                '-no-reboot']
        if iso:
            args += ['-drive', f'file={iso},format=raw,media=cdrom,readonly=on', '-boot', 'order=d']
        self.proc = subprocess.Popen(args)
        self.client = socket.socket(socket.AF_UNIX)
        self.client.settimeout(30)
        try:
            for _ in range(200):
                if self.sock.exists() or self.proc.poll() is not None:
                    break
                time.sleep(.1)
            self.client.connect(str(self.sock))
            self.stream = self.client.makefile('rb')
            assert 'QMP' in json.loads(self.stream.readline())
            self.command('qmp_capabilities')
        except BaseException:
            self.proc.terminate()
            self.proc.wait(timeout=15)
            raise

    def command(self, name, **args):
        data = json.dumps({'execute': name, 'arguments': args})
        self.client.sendall((data + '\n').encode())
        while True:
            reply = json.loads(self.stream.readline())
            if 'error' in reply:
                raise RuntimeError(reply['error'])
            if 'return' in reply:
                return reply['return']

    def expect(self, flag, seconds):
        deadline = time.monotonic() + seconds
        while time.monotonic() < deadline:
            text = self.log.read_text(errors='replace')
            if 'BTV FAILED' in text or self.proc.poll() is not None:
                break
            if 'BTV ' + flag in text:
                print('Passed', flag, flush=True)
                return
            time.sleep(1)
        raise RuntimeError(f'Expected {flag}. Inspect boot-evidence.\n{text[-3000:]}')

    def capture(self, label, check=False):
        ppm = self.tmp / 'screen.ppm'
        self.command('screendump', filename=str(ppm))
        with Image.open(ppm) as im:
            im.save(Path('evidence') / (label + '.png'))
            if check and len(set(im.convert('L').getdata())) < 12:
                raise RuntimeError('Display is blank or almost uniform')

    def key(self, *codes):
        self.command('send-key', keys=[{'type': 'qcode', 'data': c} for c in codes], **{'hold-time': 50})
        time.sleep(.13)

    def enter(self, text):
        mapping = {' ': 'spc', '/': 'slash'}
        for c in text:
            self.key(mapping.get(c, c))
        self.key('ret')

    def run(self):
        try:
            self.expect(self.mode + ' BIGSCREEN', 710)
            self.capture(self.mode, True)
            if self.mode == 'LIVE':
                self.expect('READY', 45)
                self.key('ctrl', 'alt', 'f3')
                time.sleep(3)
                self.enter('install')
                self.expect('TARGET', 150)
                self.enter('/dev/nvme0n1')
                self.expect('BACKUP', 30)
                self.enter('backed up')
                temp = ''.join(secrets.choice(string.ascii_lowercase) for _ in range(24))
                for stage in ('PASSWORD', 'REPEAT'):
                    self.expect(stage, 30)
                    self.enter(temp)
                self.expect('ERASE', 30)
                self.enter('erase /dev/nvme0n1')
                self.expect('INSTALLED', 1100)
                self.capture('installed')
        except BaseException:
            if self.proc.poll() is None:
                self.capture(self.mode + '-last')
            raise
        finally:
            self.proc.terminate()
            self.proc.wait(timeout=30)
            self.stream.close()
            self.client.close()


def main():
    Path('evidence').mkdir(exist_ok=True)
    iso, = Path('out').glob('*.iso')
    if not iso.is_file() or iso.is_symlink():
        raise ValueError('Expected a regular ISO')
    with tempfile.TemporaryDirectory() as tmp:
        tmp = Path(tmp)
        disk = tmp / 'test.qcow2'
        shutil.copyfile('/usr/share/OVMF/OVMF_VARS_4M.fd', tmp / 'vars.fd')
        subprocess.run(['qemu-img', 'create', '-f', 'qcow2', str(disk), '256000000000'], check=True)
        Guest(tmp, disk, iso).run()
        Guest(tmp, disk).run()


if __name__ == '__main__':
    main()
