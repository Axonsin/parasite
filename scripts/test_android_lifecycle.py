"""Compile and execute the production Kotlin picker/queue logic with the installed compiler."""
from pathlib import Path
import os
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
CACHE = Path.home()/'.gradle/caches/modules-2/files-2.1'
if not CACHE.exists(): CACHE=Path(os.environ.get('GRADLE_CACHE_DIR') or Path.home()/'.gradle/caches/modules-2/files-2.1')
HARNESS='''import com.rdcparasite.console.trimThumbnailCache
import com.rdcparasite.console.attachPanelSafely
import com.rdcparasite.console.PendingLaunch
import com.rdcparasite.console.ExportRequestQueue

fun main(args: Array<String>) {
  when(args.single()) {
    "missing-picker" -> for(api in 26..28) {
      val picker=PendingLaunch<Int>()
      try { picker.launch(api) { throw IllegalStateException("No DocumentsUI") }; error("must fail") }
      catch(expected: IllegalStateException) { check(expected.message == "No DocumentsUI") }
      check(picker.launch(100) {})
      check(picker.take() == 100)
    }
    "cancel-and-dispose" -> {
      val picker=PendingLaunch<Int>()
      check(picker.launch(1) {})
      check(!picker.launch(2) { error("busy launch") })
      check(picker.take() == 1); check(picker.take() == null)
      check(picker.launch(2) {}); check(picker.take() == 2)
      check(picker.launch(3) {}); picker.take()
      check(picker.launch(4) {})
    }
    "completion-window" -> {
      val queue=ExportRequestQueue(); queue.offer("first",1)
      check(queue.next()?.id == "first")
      queue.offer("second",2); check(queue.next() == null)
      check(queue.idleStartId() == null)
      check(queue.finish("first")); check(queue.idleStartId() == null)
      check(queue.next()?.id == "second")
      check(!queue.finish("first")); check(queue.active?.id == "second")
      check(queue.finish("second")); check(queue.idleStartId() == 2)
    }
    "duplicate-start" -> {
      val queue=ExportRequestQueue(); queue.offer("first",1); queue.next()
      queue.offer("first",2); check(queue.finish("first"))
      check(queue.next() == null); check(queue.idleStartId() == 2)
    }
    "panel-failure" -> {
      for (canRestore in listOf(true, false)) {
        val events=mutableListOf<String>()
        check(!attachPanelSafely({ throw IllegalStateException("addView") },
          { check(it.message == "addView"); events.add("cleared") },
          { check(events == listOf("cleared")); events.add("restored"); canRestore },
          { events.add("stopped") }))
        check(events == if(canRestore) listOf("cleared","restored") else listOf("cleared","restored","stopped"))
      }
      check(attachPanelSafely({}, { error("unexpected failure") }, { error("unexpected restore") }, { error("unexpected stop") }))
    }
    "thumbnail-lru" -> {
      val folder=java.nio.file.Files.createTempDirectory("thumb-lru").toFile()
      try {
        for ((index,name) in listOf("active.jpg","old.jpg","new.jpg").withIndex()) {
          val file=java.io.File(folder,name)
          java.io.RandomAccessFile(file,"rw").use { it.setLength(100L*1024*1024) }
          check(file.setLastModified((index+1)*1000L))
        }
        trimThumbnailCache(folder,setOf("active.jpg"))
        check(java.io.File(folder,"active.jpg").exists())
        check(!java.io.File(folder,"old.jpg").exists())
        check(java.io.File(folder,"new.jpg").exists())
        check(folder.listFiles()!!.sumOf { it.length() } <= 256L*1024*1024)
      } finally { folder.deleteRecursively() }
    }
    else -> error("unknown test")
  }
  println("PASS " + args.single())
}
'''

class AndroidLifecycleTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        if not CACHE.exists(): raise unittest.SkipTest('Installed Gradle Kotlin compiler cache unavailable')
        java=shutil.which('java')
        if not java: raise unittest.SkipTest('Installed JVM unavailable')
        cls.java=java; cls.temp=tempfile.TemporaryDirectory(); folder=Path(cls.temp.name)
        source=folder/'LifecycleHarness.kt'; source.write_text(HARNESS,encoding='utf-8')
        cls.output=folder/'classes'
        groups=['org.jetbrains.kotlin/kotlin-compiler-embeddable/2.2.21','org.jetbrains.kotlin/kotlin-stdlib/2.2.21',
                'org.jetbrains.kotlin/kotlin-script-runtime/2.2.21','org.jetbrains.kotlin/kotlin-reflect/2.2.21',
                'org.jetbrains.kotlinx/kotlinx-coroutines-core-jvm','org.jetbrains.intellij.deps/trove4j','org.jetbrains/annotations']
        jars=[str(jar) for group in groups for jar in (CACHE/group).rglob('*.jar')]
        cls.classpath=os.pathsep.join(jars)
        result=subprocess.run([java,'-cp',cls.classpath,'org.jetbrains.kotlin.cli.jvm.K2JVMCompiler',
                               '-no-stdlib','-no-reflect','-classpath',cls.classpath,'-jvm-target','1.8','-d',str(cls.output),
                               str(ROOT/'app/android/app/src/main/kotlin/com/rdcparasite/console/RequestLifecycle.kt'),str(source)],
                              capture_output=True,text=True,timeout=60)
        if result.returncode: raise RuntimeError(result.stdout+result.stderr)
    @classmethod
    def tearDownClass(cls): cls.temp.cleanup()
    def run_case(self,name):
        result=subprocess.run([self.java,'-cp',str(self.output)+os.pathsep+self.classpath,'LifecycleHarnessKt',name],capture_output=True,text=True,timeout=10)
        self.assertEqual(result.returncode,0,result.stderr); self.assertIn('PASS '+name,result.stdout)
    def test_api26_to28_missing_picker_releases_save_slot(self): self.run_case('missing-picker')
    def test_picker_cancel_and_activity_dispose_allow_future_exports(self): self.run_case('cancel-and-dispose')
    def test_old_completion_cannot_stop_new_queued_transfer(self): self.run_case('completion-window')
    def test_duplicate_start_is_consumed_once_and_uses_latest_start_id(self): self.run_case('duplicate-start')
    def test_panel_attach_failure_restores_bubble_or_stops_service(self): self.run_case("panel-failure")

    def test_thumbnail_lru_limit_preserves_active_references(self): self.run_case("thumbnail-lru")

if __name__=='__main__': unittest.main()

