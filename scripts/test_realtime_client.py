"""Exercise production realtime progress and unknown-result recovery on the JVM."""
import os,subprocess,unittest
from pathlib import Path
from test_android_lifecycle import AndroidLifecycleTests,ROOT
from test_agent_client import APP_LOCALE,CLOCK,CONTEXT,JSON,LOG,NATIVE_STRINGS

HARNESS=r'''import android.content.Context
import android.os.SystemClock
import com.rdcparasite.console.Msg
import com.rdcparasite.console.NativeStrings
import com.rdcparasite.console.RealtimeClient
import java.io.File
import java.nio.file.Files
import kotlin.concurrent.thread
import org.json.JSONObject
fun main(args: Array<String>) {
 val folder=Files.createTempDirectory("realtime-client-").toFile();val ctx=Context(folder)
 val mode=args.single();val channel=File(folder,"parasite_realtime").apply { mkdirs() }
 val marker=JSONObject("{\"api\":4,\"instance\":\"test\",\"elapsed_ms\":${SystemClock.elapsedRealtime()}}")
 File(folder,"parasite_realtime_ready").writeText("{\"api\":4,\"instance\":\"test\",\"elapsed_ms\":${SystemClock.elapsedRealtime()}}")
 val events=java.util.Collections.synchronizedList(mutableListOf<String>())
 val confirmedCaptures=java.util.Collections.synchronizedList(mutableListOf<Int>())
 com.rdcparasite.console.AgentClient.resultListeners.add { _,command,result ->
  if(command.take(2)==listOf("target","trigger"))confirmedCaptures.add(result.code)
 }
 RealtimeClient.progressListeners.add { _,message -> events.add(message) }
 var captures=0;var queries=0
 if(mode!="readonly-timeout") thread(isDaemon=true) {
  while(true) {
   channel.listFiles()?.filter { it.extension=="req" }?.forEach { req ->
    val lines=runCatching { req.readLines() }.getOrNull()
    if(lines!=null && lines.size>=7) {
     req.delete();val id=req.nameWithoutExtension;val command=lines.drop(5)
     if(command.take(2)==listOf("target","trigger")) {
      captures++;File(channel,"$id.accepted").writeText("accepted");Thread.sleep(20);File(channel,"$id.sent").writeText("sent")
      if(mode=="unknown") return@forEach
     }
     if(command.take(2)==listOf("target","query")) queries++
     Thread.sleep(30)
     File(channel,"$id.tmp").writeText(lines.take(3).joinToString("\n")+"\n0\n{\"message\":\"capture finished\"}\n")
     Files.move(File(channel,"$id.tmp").toPath(),File(channel,"$id.res").toPath(),java.nio.file.StandardCopyOption.REPLACE_EXISTING,java.nio.file.StandardCopyOption.ATOMIC_MOVE)
    }
   };Thread.sleep(3)
  }
 }
 try {
  val command=if(mode.startsWith("readonly"))listOf("log","10") else if(mode=="token")listOf("target","status") else listOf("target","trigger","session","1")
  val result=RealtimeClient.exec(ctx,command,SystemClock.elapsedRealtime()+if(mode=="unknown"||mode=="readonly-timeout")120 else 2000,marker)
  if(mode=="readonly") {check(result.ok);check(events.isEmpty())}
  if(mode=="readonly-timeout") {
   check(result.code == -2);check(events.isEmpty())
   val field=RealtimeClient::class.java.getDeclaredField("unconfirmed");field.isAccessible=true
   check((field.get(RealtimeClient) as Map<*,*>).isEmpty());check(channel.listFiles()!!.isEmpty())
  }
  if(mode=="progress") {check(result.ok);check(events.toList()==listOf(
     NativeStrings.t(ctx,Msg.realtimeSubmitting),NativeStrings.t(ctx,Msg.realtimeAccepted),NativeStrings.t(ctx,Msg.realtimeSent)));check(captures==1)}
  if(mode=="unknown") {
   check(result.code == -2);val end=SystemClock.elapsedRealtime()+4000
   val confirmedPrefix=NativeStrings.t(ctx,Msg.realtimeResultConfirmedPrefix)
   while(events.none { it.startsWith(confirmedPrefix) } && SystemClock.elapsedRealtime()<end)Thread.sleep(10)
   check(events.any { it.startsWith(confirmedPrefix) });check(captures==1);check(queries>=1)
   check(confirmedCaptures.toList()==listOf(0)) { "Late capture completion must retain its original command and publish once" }
  }
  if(mode=="token") {
   check(result.ok);val original=File(folder,"parasite_token").readText()
   check(RealtimeClient.marker(ctx)!=null) { "Test marker must use nonnegative device uptime" }
   check(com.rdcparasite.console.AgentClient.exec(ctx,"target status",1000).ok)
   val ready=com.rdcparasite.console.AgentClient::class.java.getDeclaredField("sessionReady").apply { isAccessible=true }
   check(ready.getBoolean(com.rdcparasite.console.AgentClient)) { "Realtime reads must initialize the existing token session" }
   check(File(folder,"parasite_token").readText()==original) { "Target status changed the token" }
   thread(isDaemon=true) {
    while(true) {
     val req=File(folder,"parasite_req")
     if(req.exists()) {
      val lines=req.readLines();req.delete();val modern=lines[1]=="@protocol=4";val at=if(modern)3 else 1
      val body=if(lines[at]=="status") "{\"api\":4,\"config\":{\"trigger_wait\":90,\"trigger_mode\":\"auto\"}}" else "done"
      File(folder,"legacy.tmp").writeText((if(modern)lines.take(3) else lines.take(1)).joinToString("\n")+"\n0\n"+body+"\n")
      Files.move(File(folder,"legacy.tmp").toPath(),File(folder,"parasite_res").toPath(),java.nio.file.StandardCopyOption.REPLACE_EXISTING,java.nio.file.StandardCopyOption.ATOMIC_MOVE)
     };Thread.sleep(3)
    }
   }
   check(com.rdcparasite.console.AgentClient.exec(ctx,"arm",2000).ok)
   check(File(folder,"parasite_token").readText()==original) { "Legacy discovery changed the initialized token" }
   File(folder,"parasite_realtime_ready").delete()
   val start=SystemClock.elapsedRealtime()
   check(com.rdcparasite.console.AgentClient.exec(ctx,"target trigger session 1",1000).code == -7)
   check(SystemClock.elapsedRealtime()-start<100)
   check(!File(folder,"parasite_req").exists())
  }
  println("PASS $mode")
 } finally {folder.deleteRecursively()}
}
'''

class RealtimeClientTests(AndroidLifecycleTests):
    @classmethod
    def setUpClass(cls):
        super().setUpClass();folder=Path(cls.temp.name);extra=[]
        for name,source in [('Context.kt',CONTEXT),('Log.kt',LOG),('Clock.kt',CLOCK),('JSONObject.kt',JSON),('AppLocale.kt',APP_LOCALE),('RealtimeHarness.kt',HARNESS)]:
            path=folder/name;path.write_text(source,encoding='utf8');extra.append(str(path))
        result=subprocess.run([cls.java,'-cp',cls.classpath,'org.jetbrains.kotlin.cli.jvm.K2JVMCompiler','-no-stdlib','-no-reflect','-classpath',cls.classpath,'-jvm-target','1.8','-d',str(cls.output),str(ROOT/'app/android/app/src/main/kotlin/com/rdcparasite/console/AgentClient.kt'),str(ROOT/'app/android/app/src/main/kotlin/com/rdcparasite/console/RealtimeClient.kt'),str(ROOT/'app/android/app/src/main/kotlin/com/rdcparasite/console/Listeners.kt'),str(ROOT/'app/android/app/src/main/kotlin/com/rdcparasite/console/Json.kt'),str(NATIVE_STRINGS)]+extra,capture_output=True,text=True,timeout=60)
        if result.returncode:raise RuntimeError(result.stdout+result.stderr)
    def case(self,name):
        result=subprocess.run([self.java,'-cp',str(self.output)+os.pathsep+self.classpath,'RealtimeHarnessKt',name],capture_output=True,text=True,timeout=10)
        self.assertEqual(result.returncode,0,result.stderr);self.assertIn('PASS '+name,result.stdout)
    def test_readonly_progress_cannot_overwrite_active_operation(self):self.case('readonly')
    def test_readonly_timeout_does_not_start_result_queries(self):self.case('readonly-timeout')
    def test_submit_accept_send_progress(self):self.case('progress')
    def test_unknown_capture_is_queried_without_resending(self):self.case('unknown')
    def test_realtime_then_slow_command_retains_the_same_token(self):self.case('token')

def load_tests(loader,tests,pattern):
    return unittest.TestSuite(RealtimeClientTests(name) for name in RealtimeClientTests.__dict__ if name.startswith('test_'))

if __name__=='__main__':unittest.main()

