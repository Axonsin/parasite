#!/usr/bin/env python3
"""Record actual SO build inputs before compilation, and bind exported ELF files by hash."""
import argparse
import datetime
import hashlib
import json
import pathlib
import platform
import re
import subprocess

from inspect_artifacts import inspect


def run(*args, cwd=None):
    return subprocess.check_output(args, cwd=cwd, stderr=subprocess.STDOUT).decode().strip()


def source_info(source):
    commit = run('git', '-c', f'safe.directory={source}', '-C', str(source), 'rev-parse', 'HEAD')
    status = run('git', '-c', f'safe.directory={source}', '-C', str(source), 'status', '--porcelain')
    diff = subprocess.check_output(['git', '-c', f'safe.directory={source}', '-C', str(source), 'diff', 'HEAD', '--binary'])
    digest = hashlib.sha256(commit.encode() + status.encode() + diff)
    untracked = subprocess.check_output(['git', '-c', f'safe.directory={source}', '-C', str(source), 'ls-files', '--others', '--exclude-standard', '-z'])
    for name in untracked.decode().split('\0'):
        if not name:
            continue
        digest.update(name.encode())
        path = source / name
        if path.is_file():
            with path.open('rb') as stream:
                for block in iter(lambda: stream.read(1024 * 1024), b''):
                    digest.update(block)
    version = (source / 'renderdoc/api/replay/version.h').read_text()
    major = re.search(r'#define RENDERDOC_VERSION_MAJOR\s+(\d+)', version).group(1)
    minor = re.search(r'#define RENDERDOC_VERSION_MINOR\s+(\d+)', version).group(1)
    return dict(renderdic_commit=commit, renderdic_dirty=bool(status),
                renderdoc_version=f'{major}.{minor}', source_digest=digest.hexdigest())


def cache_values(build):
    result = {}
    for line in (build / 'CMakeCache.txt').read_text().splitlines():
        if '=' in line and not line.startswith(('#', '//')):
            name, value = line.split('=', 1)
            result[name.split(':')[0]] = value
    return result


def begin(args):
    cache = cache_values(args.build)
    source = source_info(args.source)
    # GitVersionHash must agree with the snapshot, including on incremental reconfiguration.
    if cache.get('BUILD_VERSION_HASH') != source['renderdic_commit']:
        raise ValueError('CMake BUILD_VERSION_HASH does not match source commit')
    ndk_props = (args.ndk / 'source.properties').read_text()
    revision = re.search(r'Pkg.Revision\s*=\s*(.*)', ndk_props).group(1).strip()
    clang = args.ndk / 'toolchains/llvm/prebuilt/linux-x86_64/bin/clang'
    toolchain = {'ndk': revision, 'ndk_clang': run(str(clang), '--version').splitlines()[0],
                 'cmake': run('cmake', '--version').splitlines()[0],
                 'android_api': cache.get('ANDROID_PLATFORM')}
    llvm_config = pathlib.Path(cache.get('LLVM_DIR', '/nonexistent')).parent.parent.parent / 'include/llvm/Config/llvm-config.h'
    if llvm_config.is_file():
        found = re.search(r'#define LLVM_VERSION_STRING\s+"([^"]+)"', llvm_config.read_text())
        if found:
            toolchain['llvm_static_dependency'] = found.group(1)
    record = dict(schema_version=1, **source, source=str(args.source),
                  build_started_at=datetime.datetime.now(datetime.timezone.utc).isoformat(),
                  host=platform.platform(), toolchain=toolchain,
                  cmake_flags={name: cache.get(name) for name in (
                      'BUILD_ANDROID', 'ANDROID_ABI', 'ANDROID_PLATFORM', 'ANDROID_STL',
                      'USE_INTERCEPTOR_LIB', 'CMAKE_BUILD_TYPE', 'STRIP_ANDROID_LIBRARY')})
    if pathlib.Path('/etc/os-release').exists():
        record['container'] = {'platform': platform.machine(),
                               'os': pathlib.Path('/etc/os-release').read_text().strip()}
    (args.build / 'parasite-build-inputs.json').write_text(json.dumps(record, indent=2) + '\n')


def finish(args):
    record = json.loads((args.build / 'parasite-build-inputs.json').read_text())
    source = source_info(pathlib.Path(record['source']))
    if source['source_digest'] != record['source_digest']:
        raise ValueError('Source changed during build; refuse misleading provenance')
    records = []
    for name in ['libVkLayer_GLES_RenderDoc.so', 'libVkLayer_GLES_RenderDoc.so.dbg',
                 'libVkLayer_GLES_RenderDoc.stripped.so', 'rdoc-trigger', 'rdoc-capture']:
        item, _ = inspect(args.artifacts / name)
        item.pop('runtime_sections')
        item['abi'] = 'arm64-v8a'
        records.append(item)
    if records[0]['build_id'] != records[2]['build_id']:
        raise ValueError('Stripped and full libraries have different Build IDs')
    record.pop('source')
    record['build_time'] = datetime.datetime.now(datetime.timezone.utc).isoformat()
    record['artifacts'] = records
    args.output.write_text(json.dumps(record, indent=2) + '\n')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest='action', required=True)
    start = sub.add_parser('begin')
    start.add_argument('--source', type=pathlib.Path, required=True)
    start.add_argument('--build', type=pathlib.Path, required=True)
    start.add_argument('--ndk', type=pathlib.Path, required=True)
    end = sub.add_parser('finish')
    end.add_argument('--build', type=pathlib.Path, required=True)
    end.add_argument('--artifacts', type=pathlib.Path, required=True)
    end.add_argument('--output', type=pathlib.Path, required=True)
    args = parser.parse_args()
    (begin if args.action == 'begin' else finish)(args)


if __name__ == '__main__':
    main()
