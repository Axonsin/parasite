"""Back up device captures without deleting anything; verify SHA-256 at both ends."""
import argparse
import datetime
import hashlib
import json
import pathlib
import shlex
import subprocess


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--device', default='HA29QMVJ')
    parser.add_argument('--output', required=True)
    parser.add_argument('--package', help='Optionally back up one configured target')
    args = parser.parse_args()
    root = pathlib.Path(args.output).resolve()
    root.mkdir(parents=True, exist_ok=True)

    def shell(command):
        return subprocess.check_output(
            ['adb', '-s', args.device, 'shell', 'su -c ' + shlex.quote(command)],
            encoding='utf-8').strip().replace('\r', '')

    status = json.loads(shell('sh /data/adb/modules/parasite/bin/rdoc.sh status'))
    baseline = root / 'baseline-status.json'
    if not baseline.exists():
        baseline.write_text(json.dumps(status, ensure_ascii=False, indent=2), encoding='utf-8')
        (root / 'baseline-config.sh').write_text(shell('cat /data/adb/parasite/config.sh') + '\n', encoding='utf-8', newline='\n')
    manifest_path = root / 'manifest.json'
    manifest = json.loads(manifest_path.read_text(encoding='utf-8')) if manifest_path.exists() else {
        'device': args.device, 'created': datetime.datetime.now(datetime.timezone(datetime.timedelta(hours=8))).isoformat(),
        'files': []}
    entries = {entry['source']: entry for entry in manifest['files']}
    paths = []
    for target in status['targets']:
        package = target['package']
        if args.package and args.package != package:
            continue
        for location in ('media', 'data'):
            folder = f'/sdcard/Android/{location}/{package}/files/RenderDoc'
            found = shell(f'find {shlex.quote(folder)} -maxdepth 1 -type f -name "*.rdc" 2>/dev/null || true')
            paths.extend((package, location, path) for path in found.splitlines() if path)
    for number, (package, location, source) in enumerate(paths, 1):
        size, mtime = map(int, shell('stat -c "%s %Y" ' + shlex.quote(source)).split())
        device_hash = shell('sha256sum ' + shlex.quote(source)).split()[0]
        dest = (root / args.device / package / location / pathlib.PurePosixPath(source).name).resolve()
        if root not in dest.parents:
            raise ValueError('Backup path escaped the selected directory')
        previous = entries.get(source)
        if previous and previous.get('verified') and dest.is_file() and dest.stat().st_size == size:
            with dest.open('rb') as stream:
                pc_hash = hashlib.file_digest(stream, 'sha256').hexdigest()
            if pc_hash == device_hash == previous['sha256']:
                print(f'[{number}/{len(paths)}] already verified {dest.name}', flush=True)
                continue
        dest.parent.mkdir(parents=True, exist_ok=True)
        partial = dest.with_name(dest.name + '.partial')
        print(f'[{number}/{len(paths)}] pulling {size:,} bytes {dest.name}', flush=True)
        subprocess.run(['adb', '-s', args.device, 'pull', source, str(partial)], check=True)
        with partial.open('rb') as stream:
            pc_hash = hashlib.file_digest(stream, 'sha256').hexdigest()
        after_size, after_mtime = map(int, shell('stat -c "%s %Y" ' + shlex.quote(source)).split())
        after_hash = shell('sha256sum ' + shlex.quote(source)).split()[0]
        if partial.stat().st_size != size or (size, mtime, device_hash) != (after_size, after_mtime, after_hash) or pc_hash != device_hash:
            raise RuntimeError(f'Capture changed or verification failed: {source}; device file retained')
        partial.replace(dest)
        entries[source] = {'source': source, 'package': package, 'location': location,
                           'size': size, 'mtime': mtime, 'sha256': pc_hash,
                           'device_sha256': after_hash, 'backup': str(dest), 'verified': True}
        manifest['files'] = list(entries.values())
        temp = manifest_path.with_suffix('.json.tmp')
        temp.write_text(json.dumps(manifest, ensure_ascii=False, indent=2), encoding='utf-8')
        temp.replace(manifest_path)
        print(f'  SHA256 verified: {pc_hash}', flush=True)
    print(f'BACKUP_VERIFIED {len(paths)} capture(s); manifest: {manifest_path}', flush=True)


if __name__ == '__main__':
    main()
