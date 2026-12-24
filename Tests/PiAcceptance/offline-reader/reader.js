'use strict';
const fs=require('node:fs'),path=require('node:path'),assert=require('node:assert/strict');
const {pathToFileURL}=require('node:url');
const engines=require(process.env.PI_PLAYWRIGHT_CORE || 'playwright-core');
const root=process.cwd(), reader=path.resolve(__dirname,'../../../resources/Pi-Space-Reader.html');
assert.ok(root.includes('reader.') && fs.existsSync(reader), 'Use boost.sh to create the test directory');
const input=path.resolve(root,'synthetic.json'),text='</a><script>window.injected=1</script><img src="https://invalid.invalid/image">';
const tab=(link)=>({page:'Sensitive label',link,children:[]});
const source={piSpaceFormat:1,entries:[{title:text,profile:'PRIVATE_PROFILE',emoji:'🗂',theme:{colors:['#124578','url(https://invalid.invalid/img)']},favorites:[tab('file:///etc/forbidden'),tab('javascript:window.injected=2'),tab('https://user:password@invalid.invalid/')],pinned:[{title:'Project',orientation:'horizontal',children:[tab('https://alpha.invalid/item?secret=q#fragment'),tab('https://beta.invalid/topic')]}],today:[tab('https://127.0.0.1/'),tab('https://intranet/'),tab('pinote:///private')]}]};
const data=JSON.stringify(source);fs.writeFileSync(input,data);
fs.writeFileSync('bad.json','{"piSpaceFormat":1');
fs.writeFileSync('oversize.json','');fs.truncateSync('oversize.json',100*1024*1024+1);
fs.writeFileSync('many.json',JSON.stringify({piSpaceFormat:1,entries:new Array(2049).fill({title:'OK',favorites:[],pinned:[],today:[]})}));
const deep=JSON.parse(data);
for(let i=0;i<34;i++) deep.entries[0].today=[{title:'Nested',children:deep.entries[0].today}];
fs.writeFileSync('deep.json',JSON.stringify(deep));
async function exercise(name){
 const net=[],errors=[];
 const browser=await engines[name].launch({headless:true,...(name==='chromium'?{args:['--disable-background-networking','--disable-component-update','--host-resolver-rules=MAP * ~NOTFOUND']}:{})});
 try{
 const c=await browser.newContext({serviceWorkers:'block',acceptDownloads:true,offline:true});
 c.on('request',req=>{if(/^(https?|wss?|ftp):/i.test(req.url()))net.push(req.url())});
 await c.route('**/*',r=>/^(file|blob|data):/.test(r.request().url())?r.continue():r.abort('blockedbyclient'));
 const p=await c.newPage();p.setDefaultTimeout(4500);p.on('pageerror',e=>errors.push(e.message));
 for(const bad of ['bad.json','oversize.json','many.json','deep.json']){
  await p.goto(pathToFileURL(reader).href);
  await p.locator('#choose').setInputFiles(path.resolve(bad));
  await p.locator('#error').waitFor({state:'visible'});
  assert.equal(await p.locator('#editor').isVisible(),false);
  console.log('PASS',name,'rejected',bad);
 }
 await p.goto(pathToFileURL(reader).href);
 await p.locator('#choose').setInputFiles(input);
 await p.locator('#editor').waitFor();console.log(name,'selection',await p.locator('#totals').innerText());
 assert.equal(await p.locator('iframe,img,embed,object').count(),0);
 assert.equal(await p.evaluate(()=>window.injected),undefined);
 for(const format of ['html','json']){
  await p.locator('#'+format).click();await p.locator('dialog[open]').waitFor();
  assert.equal(await p.locator('#review a').count(),0);
  await p.locator('#cancel').click();await p.locator('dialog').waitFor({state:'hidden'});
  await p.locator('#'+format).click();
  const [download]=await Promise.all([p.waitForEvent('download'),p.locator('#save').click()]);
  const dest=path.resolve(name+'.'+format);await download.saveAs(dest);
  const contents=fs.readFileSync(dest,'utf8');
  assert.doesNotMatch(contents,/PRIVATE_PROFILE|Sensitive label|fragment|secret=q|user:password|pinote:|127\.0\.0|intranet/);
  if(format==='html'){
   assert.match(contents,/script-src 'none'/);
   const v=await c.newPage();await v.goto(pathToFileURL(dest).href);
   assert.equal(await v.locator('script,img,iframe,object,embed,form').count(),0);
   assert.equal(await v.evaluate(()=>window.injected),undefined);
   const links=await v.locator('a').evaluateAll(ns=>ns.map(n=>n.href));
   assert.deepEqual(links,['https://alpha.invalid/item','https://beta.invalid/topic']);
   assert.ok((await v.locator('body').innerText()).includes('<script>window.injected'));
   console.log('PASS',name,'html redacted, 2 literal links, inert title, no script or embeds');
   await v.close();
  } else {
   const pruned=JSON.parse(contents);assert.equal(pruned.entries[0].pinned[0].children.length,2);
   await p.reload();await p.locator('#choose').setInputFiles(dest);await p.locator('#editor').waitFor();
   console.log('PASS',name,'JSON reopens',await p.locator('#totals').innerText());
  }
 }
 assert.equal(fs.readFileSync(input,'utf8'),data);
 assert.deepEqual(net,[]);assert.deepEqual(errors,[]);
 console.log('PASS',name,browser.version(),'zero external request attempts, unchanged source, zero page errors');
 await c.close();
 }finally{await browser.close()}
}
(async()=>{for(const n of ['chromium','webkit']){try{await exercise(n)}catch(e){console.error(n,String(e.stack).slice(0,600));process.exitCode=1}}})();
