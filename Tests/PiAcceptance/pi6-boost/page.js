'use strict';
// Accept only this suite's known literal test marker, never a user script.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const engines = require(process.env.PI_PLAYWRIGHT_CORE);
const root = path.resolve(process.argv[2]);
assert.ok(path.basename(path.dirname(root)).startsWith('boost-review.'));
const cases = ['rollback','imported','locked','lockedOn','style','approvedOff','approvedOn','disabled'];
const marker = "document.body.dataset.reviewed = 'yes'";
async function run(engine) {
  const b = await engines[engine].launch({headless:true, ...(engine === 'chromium' ? {args:['--disable-background-networking','--disable-component-update','--host-resolver-rules=MAP * ~NOTFOUND']} : {})});
  try {
    const c = await b.newContext({offline:true, serviceWorkers:'block'});
    const attempts = [], errors = [];
    c.on('request',req => attempts.push(req.resourceType()));
    await c.route('**/*',r => r.abort('blockedbyclient'));
    for (const stage of cases) {
      const {css,js} = JSON.parse(fs.readFileSync(path.join(root,stage+'.json'),'utf8'));
      assert.equal(js, stage === 'approvedOn' ? marker : '');
      const p = await c.newPage();
      p.on('pageerror',e => errors.push(e.message));
      await p.setContent('<!doctype html><meta charset="utf-8"><p id="sample">test</p><p class="dismissed">another</p>');
      if (css) await p.addStyleTag({content:css});
      if (js) await p.addScriptTag({content:marker});
      const actual = await p.evaluate(() => [getComputedStyle(document.querySelector('#sample')).color,
        getComputedStyle(document.querySelector('.dismissed')).display, document.body.dataset.reviewed || '']);
      const styled = ['style','approvedOff','approvedOn'].includes(stage);
      assert.deepEqual(actual,[styled ? 'rgb(1, 23, 45)' : 'rgb(0, 0, 0)',styled ? 'none' : 'block',
        stage === 'approvedOn' ? 'yes' : ''],stage);
      await p.close();
    }
    assert.deepEqual(attempts, []);
    assert.deepEqual(errors, []);
    console.log('PASS',engine,b.version(),'8 page states, CSS, Zap and approved marker, no page requests or errors');
  } finally { await b.close(); }
}
(async () => { for (const engine of ['chromium','webkit']) await run(engine); })().catch(e=>{ console.error(e.message);process.exitCode=1; });
