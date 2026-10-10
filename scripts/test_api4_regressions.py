"""API 4 file identity, journal recovery, pinning, and lifecycle regressions on real shell scripts."""
import base64
import fcntl
import json
import os
from pathlib import Path
import subprocess
import time
import unittest
import test_capture_collect as fixtures


class IdentityRegressions(fixtures.CollectTests):
    # Only new regression methods are inherited into this class's suite below.
    def test_status_does_not_move_or_register(self):
        source = self.capture(fixtures.GAME, 'same.rdc')
        before = source.read_bytes()
        self.assertEqual(json.loads(self.run_script('status').stdout)['captures'], [])
        self.assertTrue(source.exists())
        self.assertEqual(source.read_bytes(), before)
        self.assertFalse((self.collect_dir / '.parasite-index').exists())

    def test_id_survives_collection_and_same_content_duplicates(self):
        source = self.capture(fixtures.GAME, 'same.rdc')
        second = self.sdcard / f'Android/data/{fixtures.OTHER}/files/RenderDoc/same.rdc'
        second.parent.mkdir(parents=True); second.write_bytes(source.read_bytes())
        os.utime(second, (time.time() - 300,) * 2)
        before = self.status()['captures']
        ids = {c['capture_id'] for c in before}
        self.assertEqual(len(ids), 2)
        self.run_script('collect', 'quick')
        after = self.status()['captures']
        self.assertEqual({c['capture_id'] for c in after}, ids)
        self.assertEqual(len(list(self.collect_dir.glob('*.rdc'))), 2)
        self.assertTrue(any('--' in c['storage_name'] for c in after))
        self.run_script('capture', 'delete', after[0]['capture_id'])
        self.assertEqual(len(self.status()['captures']), 1)
        self.assertEqual(len(list(self.collect_dir.glob('*.rdc'))), 1)

    def test_replaced_path_allocates_new_id_and_rejects_old_operation(self):
        source = self.capture(fixtures.GAME, 'same.rdc')
        old = self.status()['captures'][0]['capture_id']
        replacement = source.with_suffix('.new'); replacement.write_bytes(b'new'); replacement.replace(source)
        new = self.status()['captures'][0]['capture_id']
        self.assertNotEqual(old, new)
        self.assertNotEqual(self.run_script('capture', 'delete', old, check=False).returncode, 0)
        self.assertEqual(source.read_bytes(), b'new')

    def test_interrupted_rename_recovers_once(self):
        source = self.capture(fixtures.GAME, 'same.rdc')
        cid = self.status()['captures'][0]['capture_id']
        meta = self.collect_dir / '.parasite-index' / (cid + '.meta')
        target = self.collect_dir / 'same.rdc'
        lines = meta.read_text().splitlines()
        lines[5] = 'moving'; lines[6] = base64.b64encode(str(target).encode()).decode()
        meta.write_text('\n'.join(lines) + '\n')
        source.rename(target)
        self.run_script('capture', 'migrate')
        self.run_script('capture', 'migrate')
        current = self.status()['captures']
        self.assertEqual(len(current), 1)
        self.assertEqual(current[0]['capture_id'], cid)
        self.assertEqual(current[0]['location'], 'collected')

    def test_pin_skips_collection_and_reports_partial_delete(self):
        source = self.capture(fixtures.GAME, 'same.rdc')
        cid = self.status()['captures'][0]['capture_id']
        lock = self.data / 'capture-locks' / (cid + '.lock')
        with lock.open('w') as descriptor:
            fcntl.flock(descriptor, fcntl.LOCK_EX | fcntl.LOCK_NB)
            self.run_script('collect', 'quick')
            self.assertTrue(source.exists())
            self.assertNotEqual(self.run_script('capture', 'delete', cid, check=False).returncode, 0)
            result = self.run_script('capture', 'delete-all', '--all', check=False)
            self.assertNotEqual(result.returncode, 0)
            self.assertEqual(json.loads(result.stdout), {'deleted': [], 'failed': [cid]})
        self.run_script('collect', 'quick')
        self.assertFalse(source.exists())
        self.assertEqual(self.status()['captures'][0]['capture_id'], cid)

    def test_removed_target_and_unknown_files_are_all_deleted_explicitly(self):
        source = self.sdcard / 'Android/media/com.removed.game/files/RenderDoc/same.rdc'
        source.parent.mkdir(parents=True); source.write_bytes(b'removed')
        self.collect_dir.mkdir(parents=True); (self.collect_dir / 'unknown.rdc').write_bytes(b'legacy')
        caps = self.status()['captures']
        self.assertEqual(len(caps), 2)
        unknown = next(c for c in caps if c['name'] == 'unknown.rdc')
        self.assertEqual((unknown['package'], unknown['origin']), ('', 'legacy'))
        result = json.loads(self.run_script('capture', 'delete-all', '--all').stdout)
        self.assertEqual(set(result['deleted']), {c['capture_id'] for c in caps})
        self.assertEqual(result['failed'], [])

    def test_empty_legacy_lock_is_recovered_and_crashed_owner_releases_fd(self):
        (self.data / 'operation.lock').mkdir()
        self.run_script('capture', 'delete-all', '--all')
        lock = self.data / 'operation.lock'
        self.assertTrue(lock.is_file())
        child = subprocess.Popen(['python3', '-c', 'import fcntl,sys,time; f=open(sys.argv[1],"w"); fcntl.flock(f,fcntl.LOCK_EX); print("locked",flush=True); time.sleep(30)', str(lock)], stdout=subprocess.PIPE, text=True)
        self.assertEqual(child.stdout.readline().strip(), 'locked')
        try:
            self.assertEqual(self.run_script('capture', 'sync', check=False).returncode, 0)
            self.assertNotEqual(self.run_script('capture', 'delete-all', '--all', check=False).returncode, 0)
        finally: child.kill(); child.wait(); child.stdout.close()
        self.run_script('capture', 'delete-all', '--all')

    def test_binder_am_uses_pipe_and_preserves_failure_code(self):
        tool=self.bin/'am'
        tool.write_text('#!/bin/sh\n[ -p /proc/$$/fd/1 ] && [ -p /proc/$$/fd/2 ] || exit 71\nprintf "%s\\n" "$@"\n[ "$1" != fail ] || exit 7\n')
        tool.chmod(0o755)
        helper=str(self.module/'bin/rdoc-platform.sh');output=self.root/'private-output'
        for argument,code in [('start',0),('fail',7)]:
            result=subprocess.run(['sh','-c','. "$1"; am "$3" "quoted value" >"$2" 2>&1','sh',helper,str(output),argument],env=self.env,capture_output=True,text=True)
            self.assertEqual(result.returncode,code)
            self.assertEqual(output.read_text(),argument+'\nquoted value\n')

    def test_exited_pid_is_rejected_without_reading_open_stdin(self):
        child = subprocess.Popen(['sleep', '30'])
        helper = str(self.module/'bin/rdoc-locks.sh')
        started = subprocess.check_output(['sh', '-c', '. "$1"; process_start "$2"', 'sh', helper, str(child.pid)], text=True).strip()
        child.kill(); child.wait()
        probe = subprocess.Popen(['sh', '-c', '. "$1"; process_matches "$2" "$3" sleep', 'sh', helper, str(child.pid), started], stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
        try:
            self.assertEqual(probe.wait(timeout=2), 1)
        finally:
            if probe.poll() is None: probe.kill(); probe.wait()
            probe.stdin.close(); probe.stdout.close(); probe.stderr.close()

    def test_worker_stat_failure_always_publishes_numeric_json(self):
        source = self.capture(fixtures.GAME, 'source.rdc')
        job = self.data/'export-jobs'/'abc'; job.mkdir(parents=True)
        stat = self.bin/'stat'; stat.write_text('#!/bin/sh\nexit 1\n')
        result = subprocess.run(['sh',str(self.module/'bin/rdoc-export-worker.sh'),str(self.module),str(source),str(self.root/'part'),str(job)],env=self.env,capture_output=True,text=True)
        self.assertEqual(result.returncode,0)
        state = json.loads((job/'state.json').read_text())
        self.assertEqual((state['state'],state['bytes'],state['total']),('error',0,0))

    def test_cleanup_preserves_active_and_referenced_jobs_and_all_captures(self):
        self.capture(fixtures.GAME, 'retained.rdc')
        for identity,state in [('aaa','done'),('bbb','copying'),('ccc','done')]:
            folder=self.data/'export-jobs'/identity; folder.mkdir(parents=True)
            record=folder/'state.json'; record.write_text(json.dumps({'state':state}))
            os.utime(record,(time.time()-9*86400,)*2)
        app=self.root/'appuser/captures/exports'; app.mkdir(parents=True)
        (app/'ccc.json').write_text(json.dumps({'state':'publishing'}))
        self.run_script('capture','cleanup')
        self.assertFalse((self.data/'export-jobs/aaa').exists())
        self.assertTrue((self.data/'export-jobs/bbb').exists())
        self.assertTrue((self.data/'export-jobs/ccc').exists())
        self.assertTrue((self.game_dir/'retained.rdc').exists())

    def prepare_deployment(self):
        library=self.root/'app/lib/arm64'; library.mkdir(parents=True)
        tools=self.module/'tools'; tools.mkdir(exist_ok=True)
        (tools/fixtures.SOURCE).write_bytes(b'new-library')
        (tools/'BUNDLED_SHA256').write_text('fixedhash\n')
        checker=self.module/'bin/rdoc-layer'
        checker.write_text("#!/bin/sh\n[ \"$1\" != prepare ] || /bin/cp \"$2\" \"$3\"\necho '{}'\n")
        checker.chmod(0o755)
        (library/'libVkLayer_Parasite.so').write_bytes(b'previous-library')
        (library/'parasite-compat.conf').write_text('hook_policy=old\n')
        return library

    def test_deployment_partial_copy_rolls_back_old_layer(self):
        library=self.prepare_deployment()
        command=self.bin/'cp'
        command.write_text('#!/bin/sh\ncase "$*" in *layers/*) printf truncated > "${3}"; exit 0 ;; esac\nexec /bin/cp "$@"\n')
        command.chmod(0o755)
        result=self.run_script('arm',fixtures.GAME,check=False)
        self.assertNotEqual(result.returncode,0,result.stdout)
        self.assertEqual((library/'libVkLayer_Parasite.so').read_bytes(),b'previous-library')
        self.assertEqual((library/'parasite-compat.conf').read_text(),'hook_policy=old\n')
        self.assertFalse((self.data/'deployment-transaction').exists())

    def test_deployment_property_failure_rolls_back(self):
        library=self.prepare_deployment()
        command=self.bin/'resetprop'; command.write_text('#!/bin/sh\n[ "$2" != 1 ]\n')
        result=self.run_script('arm',fixtures.GAME,check=False)
        self.assertNotEqual(result.returncode,0)
        self.assertEqual((library/'libVkLayer_Parasite.so').read_bytes(),b'previous-library')

    def test_deployment_stop_failure_changes_no_files(self):
        library=self.prepare_deployment()
        (self.bin/'ps').write_text('#!/bin/sh\necho \"123 com.example.game:child\"\n')
        (self.bin/'ps').chmod(0o755)
        (self.bin/'am').write_text('#!/bin/sh\nexit 1\n')
        self.assertNotEqual(self.run_script('arm',fixtures.GAME,check=False).returncode,0)
        self.assertEqual((library/'libVkLayer_Parasite.so').read_bytes(),b'previous-library')
        self.run_script('capture','sync') # recovers preflight-only journal without touching deployment
        self.assertEqual((library/'libVkLayer_Parasite.so').read_bytes(),b'previous-library')

    def test_disarm_failure_retains_real_remaining_state(self):
        library=self.prepare_deployment()
        command=self.bin/'rm'; command.write_text('#!/bin/sh\ncase "$*" in *libVkLayer_Parasite.so*) exit 1 ;; esac\nexec /bin/rm "$@"\n')
        command.chmod(0o755)
        result=json.loads(self.run_script('control','disarm',fixtures.GAME,check=False).stdout)
        self.assertNotEqual(result['code'],0)
        self.assertTrue(result['state']['armed'])
        command.unlink()
        result=json.loads(self.run_script('control','disarm',fixtures.GAME,check=False).stdout)
        self.assertEqual(result['code'],0)
        self.assertFalse(result['state']['armed'])

    def test_json_control_characters_and_unicode_remain_valid(self):
        source=self.capture(fixtures.GAME,'quote"\t中文.rdc')
        current=self.status()['captures'][0]
        self.assertEqual(current['name'],source.name)

    def test_legacy_directory_lock_with_reused_pid_does_not_block(self):
        folder=self.data/'operation.lock';folder.mkdir()
        (folder/'pid').write_text(str(os.getpid()))
        self.run_script('capture','delete-all','--all')
        self.assertTrue(folder.is_file())

    def test_worker_rejects_source_replacement_after_copy(self):
        source=self.capture(fixtures.GAME,'source.rdc')
        job=self.data/'export-jobs'/'abcd';job.mkdir(parents=True)
        (self.bin/'sha256sum').write_text('#!/bin/sh\nexec /usr/bin/sha256sum "$@"\n')
        tool=self.module/'bin/rdoc-capture'
        tool.write_text('#!/bin/sh\ncp "$2" "$3"; printf replacement > "$2"\n')
        tool.chmod(0o755)
        st=source.stat();signature=f'{st.st_dev}:{st.st_ino}:{st.st_size}:{st.st_mtime_ns}'
        result=subprocess.run(['sh',str(self.module/'bin/rdoc-export-worker.sh'),str(self.module),str(source),str(self.root/'part'),str(job),signature],env=self.env,capture_output=True,text=True)
        self.assertEqual(result.returncode,0)
        state=json.loads((job/'state.json').read_text())
        self.assertEqual((state['state'],state['bytes'],state['sha256']),('error',0,''))
        self.assertEqual((self.root/'part').read_bytes(),b'x'*64)

    def test_collection_wait_budget_is_shared_across_files(self):
        first=self.capture(fixtures.GAME,'a.rdc',age_seconds=0)
        second=self.capture(fixtures.GAME,'b.rdc',age_seconds=0)
        Path(str(first)+'.growcount').write_text('0')
        result=self.run_script('collect','full','1',env={'STAT_GROW':str(first)})
        self.assertIn('pending a.rdc',result.stdout)
        self.assertIn('pending b.rdc',result.stdout)
        self.assertTrue(first.exists() and second.exists())

    def test_worker_rejects_replacement_before_it_opens_source(self):
        source=self.capture(fixtures.GAME,'source.rdc')
        st=source.stat();old=f'{st.st_dev}:{st.st_ino}:{st.st_size}:{st.st_mtime_ns}'
        replacement=source.with_suffix('.new');replacement.write_bytes(b'new');replacement.replace(source)
        job=self.data/'export-jobs'/'ab';job.mkdir(parents=True)
        output=self.root/'part';output.write_bytes(b'')
        result=subprocess.run(['sh',str(self.module/'bin/rdoc-export-worker.sh'),str(self.module),str(source),str(output),str(job),old],env=self.env,capture_output=True,text=True)
        self.assertEqual(result.returncode,0)
        self.assertEqual(json.loads((job/'state.json').read_text())['state'],'error')
        self.assertEqual(output.read_bytes(),b'')


# Imported fixture tests run in their original module; select our dedicated regression methods.
NEW_TESTS = [name for name in IdentityRegressions.__dict__ if name.startswith('test_')]
def load_tests(loader, tests, pattern):
    return unittest.TestSuite(IdentityRegressions(name) for name in NEW_TESTS)
