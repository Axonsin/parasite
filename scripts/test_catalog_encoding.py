"""Catalog field encoding: tagged plaintext fast path, legacy base64 compat, migration."""
import json
import os
from pathlib import Path
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
CATALOG = ROOT / 'module/bin/rdoc-catalog.sh'
LOCKS = ROOT / 'module/bin/rdoc-locks.sh'
PLATFORM = ROOT / 'module/bin/rdoc-platform.sh'


class CatalogEncodingTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.root = Path(self.temp.name)
        self.collect = self.root / 'collect'
        self.index = self.collect / '.parasite-index'
        self.index.mkdir(parents=True)
        self.env = dict(os.environ, COLLECT_DIR=str(self.collect), DATADIR=str(self.root / 'data'))

    def tearDown(self):
        self.temp.cleanup()

    def sh(self, script):
        prelude = f'. "{PLATFORM}"\n. "{LOCKS}"\n. "{CATALOG}"\n'
        return subprocess.run(['sh', '-c', prelude + script], env=self.env,
                              text=True, capture_output=True, timeout=30, check=True).stdout

    def test_plain_values_use_tagged_plaintext_and_roundtrip(self):
        out = self.sh('encode "plain name_1.rdc"; echo; decode "p:plain name_1.rdc"')
        self.assertEqual(out.splitlines(), ['p:plain name_1.rdc', 'plain name_1.rdc'])

    def test_non_ascii_and_edge_spaces_fall_back_to_base64(self):
        # values come through the environment so the shell never re-escapes them
        script = 'for v in "$V1" "$V2" "$V3" "$V4"; do encode "$v"; echo; decode "$(encode "$v")"; echo; done'
        env = dict(self.env, V1='帧3433.rdc', V2=' lead', V3='trail ', V4='tab\there')
        out = subprocess.run(['sh', '-c', f'. "{PLATFORM}"\n. "{LOCKS}"\n. "{CATALOG}"\n' + script],
                             env=env, text=True, capture_output=True, timeout=30, check=True).stdout
        lines = out.splitlines()
        self.assertEqual(len(lines), 8)
        expected = ('帧3433.rdc', ' lead', 'trail ', 'tab\there')
        for i in range(0, 8, 2):
            self.assertTrue(lines[i].startswith('b:'), lines[i])
            self.assertEqual(lines[i + 1], expected[i // 2])

    def test_legacy_bare_base64_still_decodes(self):
        out = self.sh('decode "5binMzQzMy5yZGM="; echo')  # base64("帧3433.rdc")
        self.assertEqual(out.strip(), '帧3433.rdc')

    def test_write_tagged_read_back_and_json(self):
        capture = self.root / 'collect' / 'game_2026.11.21_frame1.rdc'
        capture.write_bytes(b'rdc')
        out = self.sh(f'''
CID=0123456789abcdef0123456789abcdef
CPKG=com.example.game; CORIGIN=layer; CNAME=game_2026.11.21_frame1.rdc
CPATH={capture}; CSIG=$(capture_signature "{capture}"); CLOCATION=collect
CTARGET=/sdcard/Android/media/com.example.game/files/RenderDoc
catalog_write || exit 1
sed -n 3p "$INDEX/$CID.meta"; sed -n 4p "$INDEX/$CID.meta"; sed -n 7p "$INDEX/$CID.meta"
catalog_read "$CID" existing || exit 1
printf '%s\\n%s\\n' "$CNAME" "$CPATH"
catalog_json
''')
        lines = out.splitlines()
        self.assertTrue(lines[0].startswith('p:'), lines[0])
        self.assertTrue(lines[1].startswith('p:'), lines[1])
        self.assertTrue(lines[2].startswith('p:'), lines[2])
        self.assertEqual(lines[3], 'game_2026.11.21_frame1.rdc')
        self.assertEqual(lines[4], str(capture))
        entries = json.loads(lines[5])
        self.assertEqual(entries[0]['package'], 'com.example.game')
        self.assertEqual(entries[0]['name'], 'game_2026.11.21_frame1.rdc')

    def test_migrate_rewrites_legacy_meta_once(self):
        capture = self.root / 'collect' / 'old.rdc'
        capture.write_bytes(b'rdc')
        cid = 'fedcba9876543210fedcba9876543210'
        # legacy meta: untagged base64 for name/path/target
        script = f'''
legacy_b64() {{ printf '%s' "$1" | base64 | tr -d '\\n'; }}
{{
  printf '%s\\n' com.example.game layer "$(legacy_b64 old.rdc)" "$(legacy_b64 "{capture}")" "sig123" collect "$(legacy_b64 /sdcard/RenderDoc)"
}} > "$INDEX/{cid}.meta"
catalog_migrate
sed -n 3,4p "$INDEX/{cid}.meta"; sed -n 7p "$INDEX/{cid}.meta"
catalog_migrate
'''
        out = self.sh(script)
        lines = out.splitlines()
        self.assertIn('catalog: migrated 1 entries', lines)
        self.assertTrue(lines[1].startswith('p:'), lines[1])
        self.assertTrue(lines[2].startswith('p:'), lines[2])
        self.assertTrue(lines[3].startswith('p:'), lines[3])
        # second run is a no-op
        self.assertNotIn('catalog: migrated', '\n'.join(lines[4:]))

    def test_source_capture_deleted_outside_module_leaves_the_cached_list(self):
        # Metadata for a missing file is kept on purpose, so nothing under $INDEX or the
        # collection directory changes when a source capture disappears: the rendered list
        # must still be rebuilt, or the entry lingers forever and `capture delete` rejects it.
        sources = self.root / 'media' / 'com.example.game' / 'files' / 'RenderDoc'
        sources.mkdir(parents=True)
        capture = sources / 'game_2026.11.21_frame1.rdc'
        capture.write_bytes(b'rdc')
        # A second package makes the key multi-line input, and a package appearing later
        # must invalidate as well.
        (self.root / 'media' / 'com.example.other' / 'files' / 'RenderDoc').mkdir(parents=True)
        env = dict(self.env, SOURCE_ROOTS=str(self.root / 'media'))
        script = f'''
catalog_register "{capture}" com.example.game media source || exit 1
catalog_json
rm "{capture}"
catalog_json
mkdir -p "{self.root}/media/com.example.third/files/RenderDoc"
catalog_json
'''
        out = subprocess.run(['sh', '-c', f'. "{PLATFORM}"\n. "{LOCKS}"\n. "{CATALOG}"\n' + script],
                             env=env, text=True, capture_output=True, timeout=30, check=True).stdout
        before, after, wider = (json.loads(line) for line in out.splitlines()[-3:])
        self.assertEqual([e['name'] for e in before], ['game_2026.11.21_frame1.rdc'])
        self.assertEqual(after, [])


if __name__ == '__main__':
    unittest.main()
