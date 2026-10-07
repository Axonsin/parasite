#!/usr/bin/env python3
"""Package only provenance that matches the selected SO, independently of its filename."""
import hashlib
import json
from pathlib import Path
import sys


def stage(record_path, layer, output):
    if not record_path.is_file():
        if output.exists():
            output.unlink()
        return False  # Older deliverables legitimately lack provenance.
    if not 0 < record_path.stat().st_size <= 262144:
        raise ValueError('Invalid BUILD_INFO.json size')
    record = json.loads(record_path.read_text(encoding='utf-8'))
    with layer.open('rb') as stream:
        digest = hashlib.sha256()
        for block in iter(lambda: stream.read(1024 * 1024), b''):
            digest.update(block)
    sha = digest.hexdigest()
    artifact = next((item for item in record['artifacts'] if isinstance(item, dict)
                     and isinstance(item.get('sha256'), str) and item['sha256'].lower() == sha), None)
    if artifact is None:
        raise ValueError('BUILD_INFO.json does not match packaged SO; rebuild or remove stale metadata')
    record['deployment'] = {'file': 'libVkLayer_GLES_RenderDoc.so',
                            'source_artifact': artifact['file'], 'sha256': sha}
    text = json.dumps(record, ensure_ascii=False, indent=2) + '\n'
    if len(text.encode('utf-8')) > 262144:
        raise ValueError('Packaged BUILD_INFO.json exceeds runtime limit')
    output.write_text(text, encoding='utf-8')
    return True


if __name__ == '__main__':
    stage(*(Path(value) for value in sys.argv[1:]))
