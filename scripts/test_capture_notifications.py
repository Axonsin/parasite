"""Focused JVM checks for capture identity, de-duplication and the production shared cache."""
import os
import subprocess
import unittest
from pathlib import Path
from test_android_lifecycle import AndroidLifecycleTests, ROOT
from test_agent_client import APP_LOCALE, CONTEXT, NATIVE_STRINGS

AGENT = r'''package com.rdcparasite.console
import android.content.Context
import java.io.File
object AgentClient {
 val calls=java.util.concurrent.atomic.AtomicInteger()
 var fail=false
 class Result(val ok:Boolean,val text:String)
 fun exec(ctx:Context,args:List<String>,timeout:Long):Result {
  calls.incrementAndGet();Thread.sleep(20)
  File(args.last()).writeBytes(ByteArray(1024){7})
  return Result(!fail,"decode failed")
 }
}
'''
HARNESS = r'''import com.rdcparasite.console.*
import android.content.Context
import java.nio.file.Files
import kotlin.concurrent.thread
fun main(args:Array<String>) {
 val folder=Files.createTempDirectory("capture-notice-").toFile()
 try {
  val mode=args.single();val ctx=Context(folder);val id="a".repeat(32)
  when(mode) {
   "identity" -> {
    val original=CaptureNoticeIdentity("long name.rdc","com.example.game","media",1234,100)
    check(original.matches(original.copy()))
    check(!original.matches(original.copy(pkg="com.other.game")))
    check(!original.matches(original.copy(size=1235)))
    check(!original.matches(original.copy(mtime=101)))
    check(!original.matches(original.copy(origin="data")))
    check(isCaptureCommand(listOf("trigger","2","prop")))
    check(isCaptureCommand(listOf("target","trigger","session","2")))
    check(!isCaptureCommand(listOf("capture","sync")))
    check(!isCaptureCommand(listOf("target","query","id")))
   }
   "dedupe" -> {
    val ledger=CaptureNoticeLedger();val claimed=java.util.concurrent.atomic.AtomicInteger()
    val workers=(1..30).map { thread { if(ledger.claim("request","/original/file.rdc"))claimed.incrementAndGet() } }
    workers.forEach { it.join() };check(claimed.get()==1)
    check(ledger.claim("request","/original/file2.rdc"));check(ledger.claim("next","/original/file.rdc"))
   }
   "cache" -> {
    val workers=(1..12).map { thread { check(ThumbnailCache.get(ctx,id).length()==1024L) } }
    workers.forEach { it.join() };check(AgentClient.calls.get()==1)
    check(ThumbnailCache.get(ctx,id).name=="$id.jpg");check(AgentClient.calls.get()==1)
    ThumbnailCache.invalidate(ctx,id)
    check(ThumbnailCache.get(ctx,id).length()==1024L);check(AgentClient.calls.get()==2)
    check(java.io.File(folder,"captures/thumbs").listFiles()!!.none { it.name.contains("part") })
   }
   "failure" -> {
    AgentClient.fail=true;check(runCatching { ThumbnailCache.get(ctx,id) }.isFailure)
    check(java.io.File(folder,"captures/thumbs").listFiles()!!.isEmpty())
    AgentClient.fail=false;check(ThumbnailCache.get(ctx,id).length()==1024L);check(AgentClient.calls.get()==2)
    check(runCatching { ThumbnailCache.get(ctx,"invalid") }.isFailure)
   }
  }
  println("PASS $mode")
 } finally { folder.deleteRecursively() }
}
'''

class CaptureNotificationTests(AndroidLifecycleTests):
    @classmethod
    def setUpClass(cls):
        super().setUpClass()
        folder=Path(cls.temp.name);extra=[]
        for name,source in [('NoticeContext.kt',CONTEXT),('NoticeAppLocale.kt',APP_LOCALE),('NoticeAgent.kt',AGENT),('NoticeHarness.kt',HARNESS)]:
            path=folder/name;path.write_text(source,encoding='utf8');extra.append(str(path))
        native=ROOT/'app/android/app/src/main/kotlin/com/rdcparasite/console'
        result=subprocess.run([cls.java,'-cp',cls.classpath,'org.jetbrains.kotlin.cli.jvm.K2JVMCompiler','-no-stdlib','-no-reflect','-classpath',cls.classpath,'-jvm-target','1.8','-d',str(cls.output),str(native/'CaptureNoticePolicy.kt'),str(native/'ThumbnailCache.kt'),str(native/'RequestLifecycle.kt'),str(NATIVE_STRINGS)]+extra,capture_output=True,text=True,timeout=60)
        if result.returncode: raise RuntimeError(result.stdout+result.stderr)
    def case(self,name):
        result=subprocess.run([self.java,'-cp',str(self.output)+os.pathsep+self.classpath,'NoticeHarnessKt',name],capture_output=True,text=True,timeout=15)
        self.assertEqual(result.returncode,0,result.stderr);self.assertIn('PASS '+name,result.stdout)
    def test_identity_and_capture_entrypoints(self):self.case('identity')
    def test_concurrent_and_late_receipt_de_duplication(self):self.case('dedupe')
    def test_tiles_and_notifications_share_one_writer(self):self.case('cache')
    def test_failed_thumbnail_can_be_retried_without_partial_cache(self):self.case('failure')

def load_tests(loader,tests,pattern):
    return unittest.TestSuite(CaptureNotificationTests(name) for name in CaptureNotificationTests.__dict__ if name.startswith('test_'))

if __name__=='__main__':unittest.main()
