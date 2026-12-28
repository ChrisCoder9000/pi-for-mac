'use strict';
// Exercise a real signed-out browser against the loopback reader. Credentials
// stay in the temporary directory or in memory. No real clipboard or devices.
const assert = require('node:assert/strict');
const {spawn, spawnSync, execFileSync} = require('node:child_process');
const fs = require('node:fs');
const {once} = require('node:events');
const path = require('node:path');
const {chromium, webkit} = require('playwright-core');
const root = process.argv[2];
const directory = path.join(root,'ViewerLinks-Default');
const read = file => fs.readFileSync(path.join(root,file),'utf8');
const owner = command => execFileSync(path.join(root,'t'), [command], {stdio:'inherit'});
const args = port => ['-I', 'scripts/pi-viewer.py', directory, '--port', String(port)];
let host;
async function start(port=0) {
  host = spawn('python3', args(port), {stdio:['ignore','pipe','inherit']});
  const ready = await Promise.race([
    once(host.stdout, 'data'),
    once(host,'exit').then(() => {throw Error('Viewer exited before activation');})
  ]);
  assert.match(String(ready[0]), /^Pi viewer listening on 127\.0\.0\.1:/);
  return Number(read('ViewerLinks-Default/service.port'));
}
async function stop() {
  if (!host || host.exitCode != null || host.signalCode != null) return;
  const exited = once(host,'exit');
  host.kill('SIGTERM');
  await exited;
}
async function check(client, link, status, title) {
  const {page, engine, issues} = client;
  // Both headless engines stay open during revocation. Bring the intended
  // page forward so its animation frames can drive a real button click.
  await page.bringToFront();
  if (link) {
    await page.goto(link);
    if (!title) await page.locator('button').click();
  } else await page.locator('button').click();
  await page.waitForFunction(()=>!document.querySelector('#status').textContent.includes('Opening'), null, {timeout:8000});
  assert.ok((await page.locator('#status').textContent()).includes(status),engine+' rejected '+status+' with '+await page.locator('#status').textContent());
  assert.equal(await page.locator('article').isVisible(), !!title);
  assert.equal(await page.locator('h1').textContent(), title || '');
  if (title === 'Original') {
    assert.equal(await page.locator('p').textContent(), "Original π <img src='forbidden'> https://example.invalid/path?secret=review");
  } else if (title === 'Updated') assert.equal(await page.locator('p').textContent(), 'Updated π');
  assert.equal(await page.locator('img').count(),0);
  assert.equal(await page.evaluate(()=>document.documentElement.scrollWidth <= window.innerWidth),true);
  assert.equal(issues.length,0);
  console.log('PASS',engine,status,title || 'with stale content cleared');
}
(async()=>{
  const clients = [];
  const browsers = [];
  try {
    owner('prepare');
    const fixed = read('fixed-link');
    const port = await start();
    const origin='http://127.0.0.1:'+port;
    for (const n of [port, 0]) {
      const collision = spawnSync('python3',args(n),{timeout:2500});
      assert.equal(collision.status,1);
      assert.equal(Number(read('ViewerLinks-Default/service.port')),port);
    }
    console.log('PASS A second host and a port collision both failed without replacing the active host');
    owner('publish');
    const original = read('copied-link');
    const access = new URL(original).hash.slice(1);
    assert.ok(new URL(original).origin === origin && /^[0-9a-f]{64}\.[0-9a-f]{64}$/.test(access));
    const valid = {Origin:origin,Authorization:'Bearer '+access};
    const endpoint=origin+'/read';
    const response=await fetch(endpoint,{method:'POST',headers:valid});
    assert.equal(response.status,200);
    assert.equal(response.headers.get('cache-control'),'no-store');
    assert.deepEqual(Object.keys(await response.json()).sort(),['kind','text','title']);
    for (const [method,headers] of [
      ['GET',valid], ['PUT',valid], ['DELETE',valid], ['POST',{Origin:origin}],
      ['POST',{...valid,Origin:'https://example.invalid'}],
      ['POST',{...valid,Authorization:'Bearer '+access.split('.')[0]+'.'+'0'.repeat(64)}]
    ]) {
      const reply=await fetch(endpoint,{method,headers});
      assert(!reply.ok && !(await reply.text()).includes('Original'));
    }
    console.log('PASS Reader returned only title, kind and text with no-store. Wrong audience, missing key and writes rejected.');
    for (const [engine,type,executablePath] of [
      ['Chromium',chromium,process.env.PI_CHROMIUM_EXECUTABLE],['WebKit',webkit,process.env.PI_WEBKIT_EXECUTABLE]
    ]) {
      const browser = await type.launch({headless:true,executablePath,
        args:type===chromium?['--disable-background-networking','--disable-extensions','--disable-sync']:[]});
      browsers.push(browser);
      const context=await browser.newContext({viewport:{width:engine==='Chromium'?320:1040,height:800},serviceWorkers:'block'});
      const page=await context.newPage();
      const issues=[];
      page.on('request',req=>{
        if (!req.url().startsWith(origin+'/') || req.url().includes(access) || req.url().includes('secret=review')) issues.push('unexpected URL');
      });
      page.on('response',async r=>{
        if (r.url()===endpoint && r.status()===403) {
          const h=await r.request().allHeaders();
          console.log(engine, 'Loopback viewer read failed the origin check', h.origin, h['sec-fetch-site']);
        }
      });
      page.on('pageerror',()=>issues.push('script error'));
      const client={engine,page,issues};
      clients.push(client);
      await check(client,original,'Latest published','Original');
      assert.equal((await context.cookies()).length,0);
    }
    const filename=path.join(directory,access.split('.')[0]+'.viewer');
    assert.equal(fs.statSync(filename).mode & 0o777, 0o600);
    const originalRecord=fs.readFileSync(filename);
    const held=path.join(root,'unrelated');
    fs.renameSync(filename,held);
    fs.symlinkSync(held,filename);
    owner('damaged');
    assert.equal((await fetch(endpoint,{method:'POST',headers:valid})).status,404);
    assert.ok(fs.lstatSync(filename).isSymbolicLink());
    assert.ok(fs.readFileSync(held).equals(originalRecord));
    fs.unlinkSync(filename);
    fs.writeFileSync(filename,'{',{mode:0o600});
    owner('damaged');
    assert.equal((await fetch(endpoint,{method:'POST',headers:valid})).status,404);
    fs.renameSync(held,filename);
    fs.chmodSync(filename,0o644);
    owner('damaged');
    assert.equal((await fetch(endpoint,{method:'POST',headers:valid})).status,404);
    fs.chmodSync(filename,0o600);
    assert.ok(fs.readFileSync(filename).equals(originalRecord));
    console.log('PASS Reader refused a symlink, incomplete data and non-private publication without changing the saved record.');
    async function denied(reason) {
      const r=await fetch(endpoint,{method:'POST',headers:valid});
      assert.equal(r.status,404);
      assert.equal(await r.text(),'');
      console.log('PASS Existing link withheld for '+reason);
    }
    for (const [label,change] of [
      ['a missing revision', record => {delete record.revision;}],
      ['a malformed revision UUID', record => {record.revision='not-a-uuid';}],
      ['a non-canonical revision UUID', record => {record.revision=record.revision.replaceAll('-','');}],
      ['a multiline title', record => {record.content.title='First\nSecond';}],
      ['a local URL', record => {record.content.text='file:///Users/Private/Test';}],
      ['a percent-encoded local URL', record => {record.content.text='file%3A%2F%2F%2FUsers/Private/Test';}]
    ]) {
      const edited=JSON.parse(originalRecord);
      change(edited);
      try {
        fs.writeFileSync(filename,JSON.stringify(edited));
        owner('damaged');
        await denied(label);
        if(label==='a malformed revision UUID') {
          for (const client of clients) await check(client,null,'revoked');
        }
      } finally { fs.writeFileSync(filename,originalRecord); }
    }
    try {
      fs.chmodSync(directory,0o755);
      owner('damaged');
      await denied('a folder made non-private while the host was running');
      for (const client of clients) await check(client,null,'revoked');
    } finally { fs.chmodSync(directory,0o700); }
    const moved=path.join(root,'moved');
    for (const file of [path.join(directory,'service.port'),directory]) {
      fs.renameSync(file,moved);
      try { await denied(file===directory?'a moved viewer folder':'a missing port marker'); }
      finally { fs.renameSync(moved,file); }
    }
    assert.ok(fs.readFileSync(filename).equals(originalRecord));
    for (const client of clients) await check(client,null,'Latest published','Original');
    owner('save');
    for (const client of clients) await check(client,null,'Latest published','Original');
    owner('update');
    for (const client of clients) await check(client,null,'Latest published','Updated');
    await stop();
    owner('unavailable');
    for (const client of clients) await check(client,null,'Viewer unavailable');
    await start(port);
    for (const client of clients) await check(client,null,'Latest published','Updated');
    owner('revoke');
    for (const client of clients) await check(client,null,'revoked');
    owner('republish');
    for (const client of clients) {
      await check(client,original,'revoked');
      await check(client,read('second-link'),'Latest published','Updated');
    }
    await stop();
    owner('revoke');
    await start(port);
    for(const client of clients) await check(client,null,'revoked');
    owner('easel');
    for(const client of clients) await check(client,read('easel-link'),'Easel','Board');
    assert.equal(read('fixed-link'),fixed);
    console.log('PASS Two signed-out browsers saw no third-party fetches. The fixed export stayed byte-identical.');
  } finally {
    await Promise.all(browsers.map(browser=>browser.close()));
    await stop();
  }
})().catch(err=>{
  // A browser exception can include a URL. Never include a live fragment in logs.
  console.error(String(err.stack||err).replace(/#[0-9a-f]{64}\.[0-9a-f]{64}/g,'#[viewer]'));
  process.exitCode=1;
});
