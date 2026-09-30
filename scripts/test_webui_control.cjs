// Exercise the real WebUI script with delayed root callbacks, without browser dependencies.
const assert = require('node:assert/strict');
const { test } = require('node:test');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const source = fs.readFileSync(path.join(__dirname, '../module/webroot/index.html'), 'utf8')
  .match(/<script>([\s\S]*)<\/script>/)[1];

function snapshot(armed = false) {
  return { api: 3, capabilities: { fast_control: true }, armed,
    config: { active_target: 'com.example.game' }, module: { version: 'v0.5.0' },
    targets: [{ package: 'com.example.game', installed: true, deployed: armed }],
    props: {}, captures: [], agent: { running: true, pid: '123' } };
}
const tick = () => new Promise(resolve => setImmediate(resolve));

async function app() {
  const nodes = new Map();
  function element(id) {
    if (!nodes.has(id)) {
      const classes = new Set();
      nodes.set(id, { style: {}, innerHTML: '', textContent: '', disabled: false,
        classList: { toggle(name, on) { on ? classes.add(name) : classes.delete(name); },
          contains(name) { return classes.has(name); } },
        attributes: {}, setAttribute(name, value) { this.attributes[name] = value; },
        querySelectorAll() { return []; } });
    }
    return nodes.get(id);
  }
  const requests = [];
  const context = vm.createContext({ console, document: { getElementById: element }, window: {},
    confirm: () => true, requestAnimationFrame: callback => setImmediate(callback) });
  context.window.ksu = { exec(command, _options, callback) { requests.push({ command, callback }); } };
  function respond(request, body, code = 0) {
    context.window[request.callback](code, JSON.stringify(body), '');
  }
  vm.runInContext(source, context);
  assert.equal(requests.length, 1);
  respond(requests.shift(), snapshot());
  await tick();
  return { element, requests, respond, run: code => vm.runInContext(code, context) };
}

test('operation immediately shows pending; reply changes selection without another status request', async () => {
  const a = await app();
  assert(a.element('btndisarm').classList.contains('primary'));
  assert(!a.element('btnarm').classList.contains('primary'));
  const operation = a.run('changeArmed(true)');
  assert(a.element('armstate').innerHTML.includes('正在武装'));
  assert(a.element('btnarm').disabled && a.element('btndisarm').disabled);
  a.run('changeArmed(false)');
  assert.equal(a.requests.length, 0, 'paint the pending state before invoking the native bridge');
  await tick(); await tick();
  assert.equal(a.requests.length, 1);
  assert(a.requests[0].command.includes("'control' 'arm'"));
  a.respond(a.requests.shift(), { code: 0, output: 'armed', state: snapshot(true) });
  await operation;
  assert(a.element('btnarm').classList.contains('primary'));
  assert(!a.element('btndisarm').classList.contains('primary'));
  assert.equal(a.requests.length, 0);
});

test('late full snapshot cannot reverse the confirmed operation state', async () => {
  const a = await app();
  const oldRefresh = a.run('refresh()');
  const oldRequest = a.requests.shift();
  const operation = a.run('changeArmed(true)');
  await tick(); await tick();
  a.respond(a.requests.shift(), { code: 0, output: 'armed', state: snapshot(true) });
  await operation;
  a.respond(oldRequest, snapshot(false));
  await oldRefresh;
  assert(a.element('btnarm').classList.contains('primary'));
  assert(a.element('armstate').innerHTML.includes('层已寄生'));
});

test('failed arm keeps the real disarmed selection and error output', async () => {
  const a = await app();
  const operation = a.run('changeArmed(true)');
  await tick(); await tick();
  a.respond(a.requests.shift(), { code: 1, output: 'layer missing', state: snapshot(false) }, 1);
  await operation;
  assert(a.element('btndisarm').classList.contains('primary'));
  assert(!a.element('btnarm').classList.contains('primary'));
  assert(a.element('out').innerHTML.includes('layer missing'));
  assert.equal(a.requests.length, 0);
});
