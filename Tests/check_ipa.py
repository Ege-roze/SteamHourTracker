"""Verify the downloaded iPhone package without needing Xcode or a signing key."""
from pathlib import Path
import hashlib
import plistlib
import struct
import sys
import zipfile


def require(ok, message):
    if not ok:
        raise ValueError(message)


def verify(path):
    root = 'Payload/SteamHourTracker.app/'
    with zipfile.ZipFile(path) as archive:
        names = archive.namelist()
        require(len(set(names)) == len(names), 'Duplicate archive member')
        require(all(n.startswith('Payload/') and '..' not in n.split('/') for n in names), 'Unexpected IPA path')
        require(archive.testzip() is None, 'Bad ZIP checksum')
        info = plistlib.loads(archive.read(root + 'Info.plist'))
        require(info['CFBundleIdentifier'] == 'dev.egerose.SteamHourTracker', 'Unexpected bundle')
        require(info['CFBundlePackageType'] == 'APPL', 'Not an app')
        require(info['CFBundleSupportedPlatforms'] == ['iPhoneOS'], 'Not an iPhone build')
        require('1' in map(str, info['UIDeviceFamily']), 'Not configured for iPhone')
        require(info['MinimumOSVersion'] in ('26.0','26.0.0'), 'Unexpected iOS deployment target')
        require(info['CFBundleExecutable'] == 'SteamHourTracker', 'Wrong executable')
        item = archive.getinfo(root + info['CFBundleExecutable'])
        require((item.external_attr >> 16) & 0o111, 'Missing executable bit')
        data = archive.read(item)
        magic, cpu, _, kind, commands, size, _, _ = struct.unpack_from('<8I', data)
        require((magic,cpu,kind) == (0xfeedfacf,0x0100000c,2), 'Expected Mach-O arm64 executable')
        offset = 32
        device = False
        for _ in range(commands):
            tag, length = struct.unpack_from('<2I', data, offset)
            require(8 <= length <= len(data)-offset, 'Corrupt Mach-O load commands')
            if tag == 0x32:
                device = struct.unpack_from('<I', data, offset+8)[0] == 2
            offset += length
        require(device and offset == 32 + size, 'Missing iOS device build metadata')
        require(root + 'embedded.mobileprovision' not in names, 'Unexpected provisioning profile')
        print(info['CFBundleIdentifier'],info['CFBundleShortVersionString'], 'iOS',info['MinimumOSVersion'], 'arm64')
    print(hashlib.sha256(path.read_bytes()).hexdigest(), path.name)


if __name__ == '__main__':
    verify(Path(sys.argv[1]))
