"""Back up every RDC in game and collection directories, without invoking mutating legacy status."""
import os
import argparse
import datetime
import hashlib
import json
import pathlib
import shlex
import subprocess


def inventory(shell, package=None):
    command = '''for d in /sdcard/Android/media/*/files/RenderDoc /sdcard/Android/data/*/files/RenderDoc; do
  [ -d "$d" ] || continue
  find "$d" -maxdepth 1 -type f -name '*.rdc' || exit 1
done'''
    paths = sorted(set(filter(None, shell(command).splitlines())))
    if package:
        paths = [p for p in paths if pathlib.PurePosixPath(p).parts[4] == package]
    return paths


def digest_file(path):
    with path.open('rb') as stream:
        return hashlib.file_digest(stream, 'sha256').hexdigest()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--device', default=os.environ.get('ANDROID_SERIAL'))
    parser.add_argument('--adb', default='adb')
    parser.add_argument('--output', required=True)
    parser.add_argument('--package')
    parser.add_argument('--expected-count', type=int)
    args = parser.parse_args()
    root = pathlib.Path(args.output).resolve()
    root.mkdir(parents=True, exist_ok=True)
    adb = [args.adb] + (['-s', args.device] if args.device else [])
    # the serial doubles as the backup folder name; adb's own choice has no name to record
    label = args.device or 'default'

    def shell(command):
        return subprocess.check_output(adb + ['shell', 'su -c ' + shlex.quote(command)],
                                       encoding='utf-8').replace('\r', '').strip()

    paths = inventory(shell, args.package)
    if args.expected_count is not None and len(paths) != args.expected_count:
        raise RuntimeError(f'Inventory mismatch: expected {args.expected_count}, found {len(paths)}')
    manifest_path = root / 'manifest.json'
    manifest = {'device': label, 'created': datetime.datetime.now(datetime.timezone.utc).isoformat(),
                'expected_count': len(paths), 'actual_count': 0, 'complete': False, 'empty': not paths, 'files': []}

    def publish():
        temp = manifest_path.with_suffix('.json.tmp')
        temp.write_text(json.dumps(manifest, ensure_ascii=False, indent=2), encoding='utf-8')
        temp.replace(manifest_path)

    publish()
    for number, source in enumerate(paths, 1):
        signature = shell('stat -c "%d:%i:%s:%Y" ' + shlex.quote(source))
        fields = signature.split(':')
        if len(fields) != 4: raise RuntimeError(f'Invalid stat result: {source}')
        size, mtime = map(int, fields[2:])
        device_hash = shell('sha256sum ' + shlex.quote(source)).split()[0]
        identity = hashlib.sha256((source + '\0' + signature + '\0' + device_hash).encode()).hexdigest()[:32]
        dest = root / label / identity / pathlib.PurePosixPath(source).name
        dest.parent.mkdir(parents=True, exist_ok=True)
        partial = dest.with_name(dest.name + '.partial')
        print(f'[{number}/{len(paths)}] backing up {size:,} bytes {dest.name}', flush=True)
        if not (dest.is_file() and dest.stat().st_size == size and digest_file(dest) == device_hash):
            with partial.open('wb') as stream:
                subprocess.run(adb + ['exec-out', 'su -c ' + shlex.quote('cat ' + shlex.quote(source))],
                               stdout=stream, check=True)
            pc_hash = digest_file(partial)
            if partial.stat().st_size != size or pc_hash != device_hash:
                raise RuntimeError(f'Transfer verification failed: {source}')
            partial.replace(dest)
        after_signature = shell('stat -c "%d:%i:%s:%Y" ' + shlex.quote(source))
        after_hash = shell('sha256sum ' + shlex.quote(source)).split()[0]
        if signature != after_signature or device_hash != after_hash:
            raise RuntimeError(f'Capture changed during backup: {source}')
        pc_hash = digest_file(dest)
        if pc_hash != after_hash: raise RuntimeError(f'Backup checksum mismatch: {source}')
        manifest['files'].append({'identity': identity, 'source': source, 'size': size, 'mtime': mtime,
                                  'signature': signature, 'sha256': pc_hash, 'device_sha256': after_hash,
                                  'backup': str(dest), 'verified': True})
        manifest['actual_count'] = len(manifest['files'])
        publish()
    if inventory(shell, args.package) != paths: raise RuntimeError('Capture inventory changed during backup')
    if manifest['actual_count'] != manifest['expected_count']: raise RuntimeError('Backup omitted a capture')
    manifest['complete'] = bool(paths)
    publish()
    print(f'BACKUP_VERIFIED {len(paths)} capture(s); manifest: {manifest_path}' if paths else
          f'BACKUP_EMPTY: no captures found; manifest: {manifest_path}', flush=True)


if __name__ == '__main__':
    main()