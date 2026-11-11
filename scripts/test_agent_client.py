"""Run production AgentClient against a deterministic file-channel peer on the JVM."""
import os
from pathlib import Path
import subprocess
import unittest
from test_android_lifecycle import AndroidLifecycleTests, ROOT

CONTEXT='package android.content\nopen class Context(val filesDir: java.io.File) { val applicationContext: Context get() = this }\n'
LOG='package android.util\nobject Log { fun w(tag: String, msg: String, tr: Throwable? = null) {} }\n'
CLOCK='package android.os\nobject SystemClock { private val begin = System.nanoTime(); fun elapsedRealtime() = 100000L + (System.nanoTime()-begin)/1000000 }\n'
JSON=r'''package org.json
class JSONObject(private val body: String) {
 fun put(key: String, value: Any): JSONObject = this
 fun optBoolean(key: String): Boolean = Regex("\\\""+key+"\\\"\\s*:\\s*true").containsMatchIn(body)
 fun optInt(key: String): Int = optLong(key,0).toInt()
 fun optLong(key: String, default: Long): Long = Regex("\""+key+"\"\\s*:\\s*(\\d+)").find(body)?.groupValues?.get(1)?.toLong() ?: default
 fun optString(key: String, default: String): String = Regex("\""+key+"\"\\s*:\\s*\"([^\"]*)\"").find(body)?.groupValues?.get(1) ?: default
 fun optJSONObject(key: String): JSONObject? = if (body.contains("\""+key+"\"")) this else null
}
class JSONArray(val body: String) { fun length(): Int = 0; fun getJSONObject(i: Int): JSONObject = JSONObject(body) }
'''
# The production source now renders every user-visible native string through NativeStrings, which
# asks AppLocale for the language. The real AppLocale.kt pulls in SharedPreferences and the
# notification-channel refresh, so the JVM harness keeps a stub that always resolves English:
# that is exactly the default app language, and NativeStrings.t(...) then yields the en table.
APP_LOCALE=r'''package com.rdcparasite.console
object AppLocale {
 const val PREFS = "appearance"
 const val KEY = "language"
 const val DEFAULT = "en"
 val choices: List<String> = listOf("en","zh","ja","system")
 val listeners: MutableSet<() -> Unit> = java.util.concurrent.CopyOnWriteArraySet<() -> Unit>()
 fun load(context: android.content.Context) {}
 fun context(): android.content.Context? = null
 fun choice(context: android.content.Context? = null): String = DEFAULT
 fun resolved(context: android.content.Context? = null): String = "en"
 fun save(context: android.content.Context?, value: String?): Boolean = false
}
'''
NATIVE_DIR = ROOT/'app/android/app/src/main/kotlin/com/rdcparasite/console'
# Compiled next to the stubs: the real NativeStrings.kt (English table via the stub AppLocale).
NATIVE_STRINGS = NATIVE_DIR/'NativeStrings.kt'
HARNESS=r'''import android.content.Context
import com.rdcparasite.console.AgentClient
import java.io.File
import java.nio.file.Files
import kotlin.concurrent.thread
fun main(args: Array<String>) {
 val folder=Files.createTempDirectory("agent-client-").toFile(); val ctx=Context(folder)
 val commands=java.util.Collections.synchronizedList(mutableListOf<String>())
 var armCount=0
 val mode=args.single()
 thread(isDaemon=true) {
  val req=File(folder,"parasite_req"); val res=File(folder,"parasite_res")
  while(true) {
   if(req.exists()) {
    val lines=runCatching { req.readLines() }.getOrNull()
    if(lines!=null && lines.size>=2) {
     req.delete(); val modern=lines.getOrNull(1)=="@protocol=4"; val at=if(modern)3 else 1
     val command=lines[at]; commands.add(command)
     if(command=="arm") armCount++
     if(mode=="timeout" && command=="arm" && armCount==1) continue
     if(mode=="queue" && command=="arm") Thread.sleep(800)
     val body=if(command=="status") "{\"api\":4,\"config\":{\"trigger_wait\":120,\"trigger_mode\":\"socket\"}}" else "done"
     if(mode=="late" && modern) {
      File(folder,"peer.tmp").writeText(lines[0]+"\n@protocol=4\n@request=wrong-id\n0\nwrong\n")
      Files.move(File(folder,"peer.tmp").toPath(),res.toPath(),java.nio.file.StandardCopyOption.REPLACE_EXISTING,java.nio.file.StandardCopyOption.ATOMIC_MOVE); Thread.sleep(180)
     }
     File(folder,"peer.tmp").writeText((if(modern) lines.take(3) else lines.take(1)).joinToString("\n")+"\n0\n"+body+"\n")
     Files.move(File(folder,"peer.tmp").toPath(),res.toPath(),java.nio.file.StandardCopyOption.REPLACE_EXISTING,java.nio.file.StandardCopyOption.ATOMIC_MOVE)
    }
   }
   Thread.sleep(5)
  }
 }
 try {
  when(mode) {
   "old-api4" -> { check(AgentClient.exec(ctx,"target list",1000).code == -5); check(commands.toList()==listOf("status")) }
   "timeout" -> {
    check(AgentClient.exec(ctx,"arm",1000).code == -2)
    check(AgentClient.exec(ctx,"arm",1000).code == -6); check(armCount==1)
    check(AgentClient.exec(ctx,"status",1000).ok)
    check(AgentClient.exec(ctx,"arm",1000).ok); check(armCount==2)
   }
   "queue" -> {
    check(AgentClient.exec(ctx,"status",1000).ok)
    val first=thread { check(AgentClient.exec(ctx,"arm",2000).ok) }
    while(armCount==0) Thread.sleep(5)
    val started=System.nanoTime(); val next=AgentClient.exec(ctx,"status",1000,android.os.SystemClock.elapsedRealtime()-850)
    check(next.code == -2); check((System.nanoTime()-started)/1000000 < 400)
    first.join(); check(commands.count { it=="status" } == 1)
   }
   "late" -> { check(AgentClient.exec(ctx,"status",1000).ok); check(AgentClient.exec(ctx,"arm",1000).stdout == "done") }
   "budget" -> { check(AgentClient.exec(ctx,"status",1000).ok); check(AgentClient.captureTimeout()==150000L); check(AgentClient.captureTimeout("auto")==180000L) }
  }
  println("PASS "+mode)
 } finally { folder.deleteRecursively() }
}
'''

class AgentClientDeadlineTests(AndroidLifecycleTests):
 @classmethod
 def setUpClass(cls):
  super().setUpClass()
  folder=Path(cls.temp.name)
  extra=[]
  for name,source in [('Context.kt',CONTEXT),('Log.kt',LOG),('Clock.kt',CLOCK),('JSONObject.kt',JSON),('AppLocale.kt',APP_LOCALE),('AgentHarness.kt',HARNESS)]:
   path=folder/name; path.write_text(source,encoding='utf-8'); extra.append(str(path))
  result=subprocess.run([cls.java,'-cp',cls.classpath,'org.jetbrains.kotlin.cli.jvm.K2JVMCompiler','-no-stdlib','-no-reflect','-classpath',cls.classpath,'-jvm-target','1.8','-d',str(cls.output),str(ROOT/'app/android/app/src/main/kotlin/com/rdcparasite/console/AgentClient.kt'),str(ROOT/'app/android/app/src/main/kotlin/com/rdcparasite/console/RealtimeClient.kt'),str(ROOT/'app/android/app/src/main/kotlin/com/rdcparasite/console/Listeners.kt'),str(ROOT/'app/android/app/src/main/kotlin/com/rdcparasite/console/Json.kt'),str(NATIVE_STRINGS)]+extra,capture_output=True,text=True,timeout=60)
  if result.returncode: raise RuntimeError(result.stdout+result.stderr)
 def run_case(self,name):
  result=subprocess.run([self.java,'-cp',str(self.output)+os.pathsep+self.classpath,'AgentHarnessKt',name],capture_output=True,text=True,timeout=12)
  self.assertEqual(result.returncode,0,result.stderr); self.assertIn('PASS '+name,result.stdout)
 def test_old_api4_disables_only_new_target_commands(self): self.run_case('old-api4')
 def test_timeout_needs_readonly_reprobe_and_never_retries_mutation(self): self.run_case('timeout')
 def test_bridge_and_agent_queue_use_one_deadline(self): self.run_case('queue')
 def test_late_wrong_request_response_is_ignored(self): self.run_case('late')
 def test_configured_capture_budget(self): self.run_case('budget')

def load_tests(loader,tests,pattern):
 return unittest.TestSuite(AgentClientDeadlineTests(name) for name in AgentClientDeadlineTests.__dict__ if name.startswith('test_'))

if __name__=='__main__': unittest.main()

