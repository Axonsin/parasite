// Run the real WebUI script against delayed manager callbacks, without browser dependencies.
const assert = require('node:assert/strict');
const { test } = require('node:test');
const fs = require('node:fs');
const vm = require('node:vm');
const path = require('node:path');
const html = fs.readFileSync(path.join(__dirname, '../module/webroot/index.html'), 'utf8');
const source = html.match(/<script>([\s\S]*)<\/script>/)[1];
const tick = async () => { for (let i=0;i<4;i++) await new Promise(setImmediate); };
const snapshot = (armed=false, frida) => ({api:4, capabilities:{overview:true,fast_control:true},
  module:{version:'v0.5.0'}, active_target:'com.example.game', armed,
  target:{package:'com.example.game', installed:true, deployed:armed, pid:''},
  agent:{running:true, enabled:1, pid:'123'}, app:{installed:true},
  ...(frida ? {frida, config:{frida:frida.enabled, frida_port_roll:1}} : {})});
async function app(initial=snapshot()) {
  const nodes=new Map(), requests=[], timers=new Map(), historyEntries=[];
  let timerId=0;
  const element=id => {
    if (!nodes.has(id)) nodes.set(id, {hidden: new RegExp('id="'+id+'"[^>]*\\bhidden').test(html),
      disabled:false, checked:false, open:false, value:'', textContent:'', innerHTML:'',
      querySelectorAll:()=>[]});
    return nodes.get(id);
  };
  const window={scrollTo(){}};
  window.ksu={exec(command,options,callback){requests.push({command,callback});}};
  const context=vm.createContext({console,document:{getElementById:element},window,
    location:{pathname:'/index.html',search:''},
    history:{pushState(state){historyEntries.push(state);},replaceState(state){historyEntries.push(state);},
      back(){historyEntries.pop();window.onpopstate({state:historyEntries.at(-1)});}},
    setTimeout(fn){timers.set(++timerId,fn);return timerId;}, clearTimeout(id){timers.delete(id);},
    requestAnimationFrame:fn=>setImmediate(fn)});
  const respond=(request,body,code=0,stderr='')=>window[request.callback](code,typeof body==='string'?body:JSON.stringify(body),stderr);
  vm.runInContext(source,context);
  assert.equal(requests.length,1); assert(requests[0].command.endsWith("'overview'"));
  respond(requests.shift(),initial,initial===null?1:0); await tick();
  return {element,requests,timers,historyEntries,respond,window,run:code=>vm.runInContext(code,context)};
}
async function finish(a, operation, response, state=snapshot()) {
  await tick(); assert.equal(a.requests.length,1);
  a.respond(a.requests.shift(),response); await tick();
  assert.equal(a.requests.length,1); assert(a.requests[0].command.endsWith("'overview'"));
  a.respond(a.requests.shift(),state); await operation;
}

test('home has only overview and app entry, maintenance is initially hidden', async()=>{
  const a=await app();
  assert(!a.element('home').hidden); assert(a.element('maintenance').hidden);
  assert.equal(a.requests.length,0);
  const home=html.split('<section id="home"')[1].split('</section>')[0];
  for(const id of ['arm','disarm','capture','chooseTarget','diagnostics','agentStart']) assert(!home.includes('id="'+id+'"'));
  for(const id of ['frames','caps','btndelall','targets']) assert(!html.includes('id="'+id+'"'));
  assert(a.element('armed').innerHTML.includes('未附加'));
});

test('navigation and popstate return to home; new sessions start at home', async()=>{
  const a=await app(); a.element('maintenanceEntry').onclick();
  assert(a.element('home').hidden); assert(!a.element('maintenance').hidden);
  a.element('back').onclick(); assert(!a.element('home').hidden);
  assert.equal(a.historyEntries.length,1);
  a.element('maintenanceEntry').onclick(); a.window.onpopstate({state:{maintenance:false}});
  assert(!a.element('home').hidden);
  const b=await app(); assert(!b.element('home').hidden);
});

test('arming paints pending, rejects duplicates, then reads confirmed overview', async()=>{
  const a=await app(); const op=a.run('changeArmed(true)');
  assert(a.element('output').textContent.includes('附加')); assert(a.element('arm').disabled);
  a.run('changeArmed(false)'); assert.equal(a.requests.length,0);
  await tick(); assert.equal(a.requests.length,1); assert(a.requests[0].command.includes("'control' 'arm'"));
  a.respond(a.requests.shift(),{code:0,output:'armed'}); await tick();
  a.respond(a.requests.shift(),snapshot(true)); await op;
  assert(a.element('armed').innerHTML.includes('已附加')); assert(!a.element('disarm').disabled);
});

test('disarm is immediate after paint, with no countdown; capture is fixed at one frame', async()=>{
  const a=await app(snapshot(true)); const op=a.run('changeArmed(false)'); await tick();
  assert(a.requests[0].command.endsWith("'control' 'disarm'"));
  a.respond(a.requests.shift(),{code:0,output:'disarmed'}); await tick(); a.respond(a.requests.shift(),snapshot()); await op;
  const capture=a.element('capture').onclick(); await tick();
  assert(a.requests[0].command.endsWith("'trigger' '1'"));
  a.respond(a.requests.shift(),'saved'); await tick(); a.respond(a.requests.shift(),snapshot()); await capture;
});

test('late overview cannot reverse state after a mutation', async()=>{
  const a=await app(); const old=a.run('refresh()'); const request=a.requests.shift();
  const op=a.run("mutate(['control','arm'],'附加')");
  await finish(a,op,{code:0,output:'armed'},snapshot(true));
  a.respond(request,snapshot(false)); await old;
  assert(a.element('armed').innerHTML.includes('已附加'));
});

test('failed commands show errors and actual state; status failure retains marked stale data', async()=>{
  const a=await app(); const op=a.run('changeArmed(true)'); await tick();
  a.respond(a.requests.shift(),'missing layer',1); await tick(); a.respond(a.requests.shift(),snapshot()); await op;
  assert(a.element('output').textContent.includes('missing layer'));
  const refresh=a.run('refresh()'); a.respond(a.requests.shift(),'bad JSON'); await refresh;
  assert(a.element('freshness').textContent.includes('上次状态'));
  assert(a.element('arm').disabled); assert(!a.element('agentStart').disabled);
});

test('agent recovery works when initial overview failed', async()=>{
  const a=await app(null); assert(!a.element('agentStart').disabled);
  assert(a.element('armed').innerHTML.includes('未知')); assert(a.element('chooseTarget').disabled);
  await finish(a,a.element('agentStart').onclick(),'started');
  assert(a.element('error').hidden);
});

test('agent stop and boot setting use existing commands', async()=>{
  const a=await app(); const stopped=snapshot(); stopped.agent.running=false;
  const stop=a.element('agentStop').onclick(); await tick();
  assert(a.requests[0].command.endsWith("'agent' 'stop'"));
  a.respond(a.requests.shift(),'stopped'); await tick(); a.respond(a.requests.shift(),stopped); await stop;
  a.element('agentBoot').checked=false;
  const boot=a.element('agentBoot').onchange(); await tick(); assert(a.requests[0].command.endsWith("'set' 'agent' '0'"));
  a.respond(a.requests.shift(),'saved'); await tick(); stopped.agent.enabled=0; a.respond(a.requests.shift(),stopped); await boot;
  assert(!a.element('agentBoot').checked);
});

test('app launch is explicit and does not mutate module or agent', async()=>{
  const a=await app(); const op=a.element('openApp').onclick();
  assert.equal(a.requests[0].command,"am start -n 'com.rdcparasite.console/.MainActivity'");
  a.respond(a.requests.shift(),'Starting: Intent'); await op; assert.equal(a.requests.length,0);
  const failure=a.element('openApp').onclick(); a.respond(a.requests.shift(),'Error type 3\nActivity does not exist.'); await failure;
  assert(a.element('output').textContent.includes('打开应用失败'));
  const s=snapshot(); s.app.installed=false; const b=await app(s);
  assert(b.element('openApp').hidden); assert(!b.element('installHelp').hidden);
});

test('picker searches names and registers before switching; armed selection is blocked', async()=>{
  const a=await app(); a.window.ksu.listPackages=async()=>['com.example.game','com.example.other'];
  a.window.ksu.getPackagesInfo=async()=>[{packageName:'com.example.other',appLabel:'其他应用'}];
  await a.run('pickPackages()'); a.element('search').value='其他'; a.element('search').oninput();
  assert(a.element('pkglist').innerHTML.includes('com.example.other')); assert(!a.element('pkglist').innerHTML.includes('com.example.game'));
  const select=a.run("selectTarget('com.example.other')"); await tick();
  assert(a.requests[0].command.includes("'target-add' 'com.example.other'")); a.respond(a.requests.shift(),'added'); await tick();
  assert(a.requests[0].command.includes("'select-target' 'com.example.other'")); a.respond(a.requests.shift(),'selected'); await tick();
  const s=snapshot(); s.active_target=s.target.package='com.example.other'; a.respond(a.requests.shift(),s); await select;
  const b=await app(snapshot(true)); await b.run('pickPackages()'); assert.equal(b.requests.length,0); assert(b.element('chooseTarget').disabled);
});

test('diagnostics are lazy and failed reads are independent', async()=>{
  const a=await app(); assert.equal(a.requests.length,0);
  a.element('diagnostics').open=true; const op=a.run('loadDiagnostics()');
  assert.equal(a.requests.length,2); assert(a.requests[0].command.endsWith("'status'")); assert(a.requests[1].command.endsWith("'log' '120'"));
  a.respond(a.requests.shift(),{api:4,captures:[{name:'hidden.rdc'}]}); a.respond(a.requests.shift(),'log failed',1); await op;
  assert(!a.element('detailState').textContent.includes('hidden.rdc')); assert(a.element('detailLog').textContent.includes('log failed'));
});

test('timeout never reissues a mutation and late callback is ignored', async()=>{
  const a=await app(); const op=a.run('changeArmed(true)'); await tick(); const original=a.requests.shift();
  assert.equal(a.timers.size,1); a.timers.values().next().value(); await tick();
  assert(a.element('output').textContent.includes('不会自动重试'));
  assert.equal(a.requests.length,1); assert(a.requests[0].command.endsWith("'overview'"));
  a.respond(a.requests.shift(),snapshot(true)); await op;
  a.respond(original,{code:0,output:'late'}); assert.equal(a.requests.length,0);
});


test('capture binds cached session and a failed session never falls back to global trigger', async()=>{
  const initial={...snapshot(true), target_control:{state:'connected',session:'chosen-session'}};
  const a=await app(initial);const operation=a.element('capture').onclick();await tick();
  assert(a.requests[0].command.includes("'target' 'trigger' 'chosen-session' '1'"));
  a.respond(a.requests.shift(),'stale session',1);await tick();
  assert.equal(a.requests.length,1);assert(a.requests[0].command.endsWith("'overview'"));
  a.respond(a.requests.shift(),snapshot());await operation;
  assert(a.element('output').textContent.includes('失败'));
});

test('layer sources are capability gated and cannot arm missing external source', async()=>{
  const state=snapshot();state.capabilities.layer_sources=true;
  state.layer_selection={source:'extended',available:false,reason:'未扫描到可使用的 SO',features:{},effective_trigger_mode:'socket'};
  const a=await app(state);
  assert(a.element('arm').disabled);assert(!a.element('layerScan').disabled);
  assert(a.element('layerInfo').textContent.includes('socket'));
  assert(a.element('layerInfo').textContent.includes('未扫描到'));
  state.armed=true;a.run('STATE.armed=true; render()');assert(a.element('layerBundled').disabled);
});
test('source mutation is never replayed on timeout', async()=>{
  const state=snapshot();state.capabilities.layer_sources=true;
  const a=await app(state);const op=a.element('layerExtended').onclick();await tick();
  const request=a.requests.shift();assert(request.command.includes("'layer' 'select' 'extended'"));
  [...a.timers.values()][0]();await tick();
  assert.equal(a.requests.length,1);assert(a.requests[0].command.endsWith("'overview'"));
  a.respond(a.requests.shift(),state);await op;
  assert(a.element('output').textContent.includes('请求超时'));
});

test('frida badge reflects snapshot and stays unknown on old modules', async()=>{
  const a=await app(snapshot(false,{enabled:1,payload:true,deployed:true,port:27321}));
  assert(a.element('frida').innerHTML.includes('已部署 · 27321'));
  const b=await app(snapshot(false,{enabled:1,payload:true,deployed:false,port:27042}));
  assert(b.element('frida').innerHTML.includes('已启用 · 27042'));
  const c=await app(snapshot(false,{enabled:0,payload:false,deployed:false,port:27042}));
  assert(c.element('frida').innerHTML.includes('未启用'));
  const d=await app((()=>{const s=snapshot();delete s.frida;return s;})());
  assert(d.element('frida').innerHTML.includes('未知'));
  assert(!d.element('fridaBoot').disabled);
});

test('frida toggles send set commands and refresh overview', async()=>{
  const a=await app(snapshot(false,{enabled:0,payload:true,deployed:false,port:27042}));
  a.element('fridaBoot').checked=true;
  const op=a.element('fridaBoot').onchange(); await tick();
  assert(a.requests[0].command.includes("'set' 'frida' '1'"));
  a.respond(a.requests.shift(),{code:0,output:'frida=1'}); await tick();
  assert(a.requests[0].command.endsWith("'overview'"));
  a.respond(a.requests.shift(),snapshot(false,{enabled:1,payload:true,deployed:false,port:27042})); await op;
  assert(a.element('fridaBoot').checked);
  a.element('fridaPortRoll').checked=false;
  const op2=a.element('fridaPortRoll').onchange(); await tick();
  assert(a.requests[0].command.includes("'set' 'frida_port_roll' '0'"));
  a.respond(a.requests.shift(),{code:0,output:'frida_port_roll=0'}); await tick();
  a.respond(a.requests.shift(),snapshot(false,{enabled:1,payload:true,deployed:false,port:27042})); await op2;
});

test('frida toggles are locked while armed', async()=>{
  const a=await app(snapshot(true,{enabled:1,payload:true,deployed:true,port:27555}));
  assert(a.element('fridaBoot').disabled);
  assert(a.element('fridaPortRoll').disabled);
  assert(!a.element('fridaHint').hidden);
  assert(a.element('frida').innerHTML.includes('已部署 · 27555'));
});
