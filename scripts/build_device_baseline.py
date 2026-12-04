"""Snapshot the installed module and its config dir into a restorable baseline archive.

The rollback scripts restore by unpacking this archive over /, so it must carry the whole
module tree and the whole state directory -- including the deployed layer copies under
layers/, without which a restored install could not arm a target.

data/adb/parasite/backups is excluded. repair-install writes package-database snapshots
there, and development snapshots used to collect there too; neither belongs in a
restorable install, and together they were what turned a ~120MB archive into ~900MB.
"""
import os
import argparse
import hashlib
import json
import shlex
from pathlib import Path

from validate_release import Device

TREES = ('data/adb/modules/parasite', 'data/adb/parasite')
DEFAULT_EXCLUDE = ('data/adb/parasite/backups',)
DEFAULT_REMOTE = '/data/local/tmp/parasite-baseline.tar'
# What makes an archive restorable: the module identity and the capture layer itself.
REQUIRED = (
    'data/adb/modules/parasite/module.prop',
    'data/adb/modules/parasite/tools/libVkLayer_GLES_RenderDoc.so',
)


def build(d, folder, excludes=DEFAULT_EXCLUDE, remote=DEFAULT_REMOTE, log=print):
    """Create the archive on the device, verify it, pull it into folder; return its sha256."""
    folder = Path(folder).resolve()
    folder.mkdir(parents=True, exist_ok=True)
    exclude_args = ' '.join('--exclude ' + shlex.quote(item) for item in excludes)
    trees = ' '.join(shlex.quote(item) for item in TREES)
    log('archiving on device: ' + trees)
    log('excluded: ' + ', '.join(excludes))
    d.root('rm -f ' + shlex.quote(remote), timeout=300)
    d.root(f'tar -cf {shlex.quote(remote)} {exclude_args} -C / {trees}', timeout=1800)
    listing = d.root('tar -tf ' + shlex.quote(remote), timeout=900).stdout.splitlines()
    leaked = [name for name in listing if '/backups/' in name or name.endswith('/backups')]
    assert not leaked, 'archive still carries backup entries: ' + ', '.join(leaked[:3])
    missing = [item for item in REQUIRED
               if not any(name == item or name.startswith(item) for name in listing)]
    assert not missing, 'archive is not restorable, missing: ' + ', '.join(missing)
    digest = d.hash(remote)
    local = folder / 'device-baseline.tar'
    d.adb('pull', remote, str(local), timeout=1800)
    pulled = hashlib.file_digest(local.open('rb'), 'sha256').hexdigest()
    assert pulled == digest, 'pulled archive differs from the device copy'
    log(f'{local}  {local.stat().st_size} bytes  sha256 {digest}')
    return digest


def record_manifest(path, digest):
    """Refresh whichever baseline hash key this bundle's manifest uses."""
    path = Path(path)
    if not path.is_file():
        raise SystemExit(f'no manifest at {path}')
    data = json.loads(path.read_text(encoding='utf8'))
    updated = []
    files = data.get('files')
    # rollback_layer_release.py reads manifest['files']['device-baseline.tar'];
    # rollback_release.py reads prepared['archive_sha256']. Update whichever is present.
    if isinstance(files, dict) and 'device-baseline.tar' in files:
        files['device-baseline.tar'] = digest
        updated.append('files["device-baseline.tar"]')
    if 'archive_sha256' in data:
        data['archive_sha256'] = digest
        updated.append('archive_sha256')
    if not updated:
        raise SystemExit(f'{path} records no baseline hash for device-baseline.tar')
    path.write_text(json.dumps(data, ensure_ascii=False, indent=2) + '\n',
                    encoding='utf8', newline='\n')
    return updated


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--device', default=os.environ.get('ANDROID_SERIAL'))
    parser.add_argument('--out', type=Path, required=True,
                        help='local directory to pull the archive into')
    parser.add_argument('--exclude', action='append', default=None,
                        help='device-relative path to leave out (repeatable)')
    parser.add_argument('--remote', default=DEFAULT_REMOTE,
                        help='device-side path for the archive')
    parser.add_argument('--manifest', type=Path,
                        help='bundle manifest whose baseline hash to update')
    parser.add_argument('--remove-remote', action='store_true',
                        help='delete the device-side archive when finished')
    parser.add_argument('--dry-run', action='store_true',
                        help='print the commands without archiving')
    args = parser.parse_args(argv)
    excludes = tuple(args.exclude) if args.exclude else DEFAULT_EXCLUDE
    if args.dry_run:
        exclude_args = ' '.join('--exclude ' + shlex.quote(item) for item in excludes)
        print('tar -cf ' + args.remote + ' ' + exclude_args + ' -C / ' + ' '.join(TREES))
        print(f'{args.device}: pull {args.remote} -> {args.out}/device-baseline.tar')
        return
    d = Device(args.device)
    digest = build(d, args.out, excludes, args.remote)
    if args.manifest is not None:
        print('recorded ' + ', '.join(record_manifest(args.manifest, digest)))
    if args.remove_remote:
        d.root('rm -f ' + shlex.quote(args.remote))
    print('BASELINE PASS: ' + digest)


if __name__ == '__main__':
    main()
