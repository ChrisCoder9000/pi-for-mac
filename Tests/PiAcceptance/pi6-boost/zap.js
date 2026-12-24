'use strict';
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const {pathToFileURL} = require('node:url');
const {execFileSync} = require('node:child_process');
const root = path.resolve(process.argv[2]);
assert.ok(path.basename(root).startsWith('zap-review.'));
const engines = require(process.env.PI_PLAYWRIGHT_CORE || 'playwright-core');
const helper = (...args) => execFileSync(path.join(root,'helper'), args, {encoding:'utf8'});
const zap = helper();
const fixture = path.join(root,'dynamic.html');
const markup = (mode,zoom,order) => '<!doctype html><meta charset="utf-8"><style>html{zoom:'+zoom+'}body{margin:40px}input{display:block;width:700px;height:40px;box-sizing:border-box;margin-bottom:8px;}</style>' +
  order.map(name=>'<input '+(name==='sponsor' && mode==='class'?'class="sponsored"':'id="'+name+'"')+' data-name="'+name+'" value="'+name+'">').join('');
const positions = p=>p.evaluate(()=>[...document.querySelectorAll('input')].map(el=>{
  const r=el.getBoundingClientRect();return [el.dataset.name,...[r.left,r.top,r.width,r.height].map(Math.round)];
}));
async function run(engine) {
  const b = await engines[engine].launch({headless:true,...(engine==='chromium'?{args:['--disable-background-networking','--disable-component-update','--host-resolver-rules=MAP * ~NOTFOUND']}:{})});
  try {
    const c = await b.newContext({offline:true,serviceWorkers:'block',viewport:{width:1440,height:950}});
    const requests=[],errors=[];
    c.on('request',r=>{if(!r.url().startsWith('file:')) requests.push(r.url())});
    await c.route('**/*',r=>r.request().url().startsWith('file:')?r.continue():r.abort('blockedbyclient'));
    for (const zoom of [1,1.5]) for (const mode of ['id','class']) {
      const first=['lead','sponsor','sibling'];
      const moved=['extra','sibling','lead','sponsor','final'];
      fs.writeFileSync(fixture,markup(mode,zoom,first));
      const p=await c.newPage();
      p.on('pageerror',e=>errors.push(e.message));
      await p.goto(pathToFileURL(fixture).href);
      const old = await positions(p);
      await p.addScriptTag({content:zap});
      const pick = async () => p.evaluate(()=>{
        const e=document.querySelector('[data-name=sponsor]');
        e.dispatchEvent(new MouseEvent('mousemove',{bubbles:true}));e.click();
        return JSON.parse(window.__craZap.state());
      });
      const held=await pick();
      assert.equal(held.candidates[0],1);
      assert.equal(held.selectors[0],mode==='id'?'#sponsor':'input.sponsored');
      // Zap surrounds the target with a four-point highlight on each edge.
      const outline = old[1].slice(1).map((n,i)=>n+(i<2?-4:8));
      assert.ok(held.highlight.every((n,i)=>Math.abs(n-outline[i])<=1),JSON.stringify({engine,zoom,outline,seen:held.highlight}));
      const [x,,width]=held.popover;
      assert.ok(Math.abs((x+width/2)-(old[1][1]+old[1][3]/2))<=2);
      assert.equal(await p.evaluate(()=>{window.__craZap.press('cancel');return window.__craZap.take()}),'');
      assert.deepEqual(await positions(p),old);
      await pick();
      const raw=await p.evaluate(()=>{let z=window.__craZap;z.press('this');const picked=z.take();z.stop();return picked;});
      const {on,undo,restore}=JSON.parse(helper(raw));
      await p.addStyleTag({content:on});
      assert.deepEqual((await positions(p)).filter(row=>!row[3]).map(row=>row[0]),['sponsor']);
      fs.writeFileSync(fixture,markup(mode,zoom,moved));
      await p.reload();
      const baseline=await positions(p);
      assert.deepEqual(baseline.map(r=>r[0]),moved);
      const set=await p.addStyleTag({content:on});
      assert.deepEqual((await positions(p)).filter(row=>!row[3]).map(row=>row[0]),['sponsor']);
      await p.focus('#lead');
      await p.keyboard.press('Tab');
      assert.equal(await p.evaluate(()=>document.activeElement.dataset.name),'final');
      for(const rule of [undo,restore]) {
        await set.evaluate((el,text)=>{el.textContent=text;},rule);
        assert.deepEqual(await positions(p),baseline);
        await p.focus('#lead');
        await p.keyboard.press('Tab');
        assert.equal(await p.evaluate(()=>document.activeElement.dataset.name),'sponsor');
        await set.evaluate((el,text)=>{el.textContent=text;},on);
      }
      await set.evaluate((el,text)=>{el.textContent=text;},undo);
      await p.reload();
      assert.deepEqual(await positions(p),baseline);
      console.log('PASS C20',engine,mode,zoom,'outline, popover, cancel, reload, stable target, reordered siblings, layout and Tab order after undo and shelf restore');
      await p.close();
    }
    assert.deepEqual(requests,[]);assert.deepEqual(errors,[]);
  } finally {await b.close()}
}
(async()=>{for(const n of ['chromium','webkit'])await run(n)})().catch(err=>{console.error(err.stack);process.exitCode=1;});
