'use strict';
// Only a synthetic solid-color canvas, an embedded PNG, and a live local MediaStream.
const assert=require('node:assert/strict');
const fs=require('node:fs'),path=require('node:path');
const engines=require(process.env.PI_PLAYWRIGHT_CORE);
const root=path.resolve(process.argv[2]);
assert.ok(path.basename(path.dirname(root)).startsWith('boost-boundaries.'));
const {css,script,adopt}=JSON.parse(fs.readFileSync(path.join(root,'media.json'),'utf8'));
assert.ok(css.includes('selector(html:has(video))'));
assert.ok(script.endsWith('window.marker = (window.marker || 0) + 1'));
assert.ok(adopt.includes('window===window.top'));
async function pixels(page) {
  const shot=await page.screenshot({type:'png'});
  return page.evaluate(async data=>{
    const ref=new Image();ref.src='data:image/png;base64,'+data;
    await ref.decode();
    const canvas=document.createElement('canvas');
    canvas.width=ref.width;canvas.height=ref.height;
    const context=canvas.getContext('2d');context.drawImage(ref,0,0);
    return ['still','film','swatch'].map(id=>{
      const r=document.getElementById(id).getBoundingClientRect();
      return Array.from(context.getImageData(r.x+r.width/2,r.y+r.height/2,1,1).data).slice(0,3);
    });
  },shot.toString('base64'));
}
// Every document request is fulfilled by this test while the browser is offline.
// Use the actual top-page script and stylesheet guard in real JS frame contexts.
async function boundaries(browser,name) {
  const c=await browser.newContext({offline:true,serviceWorkers:'block'});
  const expected=new Map([
    ['https://fixture.invalid/start','<p id="work">parent</p><iframe src="/frame"></iframe><iframe src="https://other.invalid/frame"></iframe>'],
    ['https://fixture.invalid/frame','<p id="work">same</p>'],
    ['https://other.invalid/frame','<p id="work">other</p>'],
    ['https://badfixture.invalid/after','<p id="work">similar</p>']
  ]);
  const unmatched=[];
  await c.route('**/*',route=>{
    const url=route.request().url();
    if(expected.has(url))return route.fulfill({status:200,contentType:'text/html',body:'<!doctype html>'+expected.get(url)});
    unmatched.push(url);
    return route.abort('blockedbyclient');
  });
  const p=await c.newPage();
  const exercise=async(frame,permitted)=>{
    const state=await frame.evaluate(({script,adopt})=>{
      const page=document.getElementById('work');
      const style=()=>getComputedStyle(page).color;
      const before=style();
      let rejected=false;
      try{(0,eval)(script)}catch(e){if(!String(e).includes("this page's boost is for"))throw e;rejected=true}
      (0,eval)(adopt);
      (0,eval)(adopt);
      return [window.marker||0,rejected,document.adoptedStyleSheets.length,before!==style()];
    },{script,adopt});
    assert.deepEqual(state,permitted?[1,false,1,true]:[0,true,0,false],frame.url()+' '+JSON.stringify(state));
  };
  await p.goto('https://fixture.invalid/start');
  assert.equal(p.frames().length,3);
  for(const frame of p.frames())await exercise(frame,frame===p.mainFrame());
  await p.goto('https://badfixture.invalid/after');
  await exercise(p.mainFrame(),false);
  await p.goBack();
  const prior=await p.evaluate(()=>window.marker||0);
  if(!prior)await exercise(p.mainFrame(),true);
  assert.equal(await p.evaluate(()=>window.marker),1);
  assert.deepEqual(unmatched,[]);
  console.log('PASS',name,'same-site and cross-site frames blocked, top document styled once, lookalike blocked, back navigation, every URL intercepted');
  await c.close();
}
async function run(name) {
  const browser=await engines[name].launch({headless:true,...(name==='chromium'?{args:['--disable-background-networking','--disable-component-update','--host-resolver-rules=MAP * ~NOTFOUND']}: {})});
  try {
    await boundaries(browser,name);
    for(const colorScheme of ['light','dark']) {
      const c=await browser.newContext({offline:true,colorScheme,serviceWorkers:'block',viewport:{width:640,height:380}});
      let attempts=0;
      c.on('request',()=>attempts++);
      await c.route('**/*',r=>r.abort('blockedbyclient'));
      const p=await c.newPage();
      await p.setContent('<!doctype html><meta name="color-scheme" content="light dark"><style>body{display:flex;gap:12px}picture,img,video,section{display:block;width:100px;height:100px}section{background:rgb(237,102,46)}</style><picture><img id="still"></picture><div><video muted playsinline id="film"></video></div><section id="swatch"></section>');
      const playing=await p.evaluate(async ()=>{
        const source=document.createElement('canvas');
        source.width=source.height=100;
        const ctx=source.getContext('2d');
        ctx.fillStyle='rgb(237,102,46)';ctx.fillRect(0,0,100,100);
        const pic=document.querySelector('img');pic.src=source.toDataURL();await pic.decode();
        const video=document.querySelector('video');
        const stream=source.captureStream(10);
        video.muted=true;video.srcObject=stream;
        const redraw=setInterval(()=>ctx.fillRect(0,0,100,100),50);
        await Promise.race([video.play(),new Promise((_,fail)=>setTimeout(()=>fail(new Error('synthetic video timeout')),3500))]);
        await new Promise(resolve=>setTimeout(resolve,300));
        clearInterval(redraw);
        return !video.paused&&video.videoWidth===100;
      });
      assert.equal(playing,true);
      const before=await pixels(p);
      const sheet=await p.addStyleTag({content:css});
      const after=await pixels(p);
      assert.ok(before[1][0]>210 && before[1][2]<65,JSON.stringify(before));
      assert.deepEqual(after.slice(0,2),before.slice(0,2));
      assert.notDeepEqual(after[2],before[2]);
      await sheet.evaluate(el=>el.remove());
      assert.deepEqual(await pixels(p),before);
      assert.equal(attempts,0);
      console.log('PASS',name,colorScheme,'image',before[0],'live video',before[1],'control swatch changed to',after[2],'reset exactly, no requests');
      await c.close();
    }
  } finally {await browser.close()}
}
(async()=>{for(const n of ['chromium','webkit'])await run(n)})().catch(err=>{console.error(err.message);process.exitCode=1});
