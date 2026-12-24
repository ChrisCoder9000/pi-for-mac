'use strict';
// Run with node Tests/PiSpaceReaderTests.js. Synthetic in-memory exports only.
const assert=require('node:assert/strict');
const fs=require('node:fs');
const vm=require('node:vm');
const html=fs.readFileSync(require('node:path').join(__dirname,'../resources/Pi-Space-Reader.html'),'utf8');
const source=html.split('<script>')[1].split('</script>')[0];
new vm.Script(source);
const digest=require('node:crypto').createHash('sha256').update(source).digest('base64');
assert.ok(html.includes("script-src 'sha256-"+digest+"'"),'CSP permits only the embedded reader script');
const context={URL};
vm.runInNewContext(source.split('// Application controls.')[0],context);
const {inspect,parseFile,selectedCopy,recipient,select}=context;
const tab=(link,page='Private page')=>({link,page,children:[]});
const suspicious='</a><script>alert(1)</script><img src=x>';
const space={title:suspicious,profile:'NEVER INCLUDE',emoji:'🗂',extra:'NEVER INCLUDE',
  theme:{colors:['#55AE79','url(https://example.invalid)'],profile:'NEVER INCLUDE'},
  favorites:[tab('file:///tmp/x'),tab('pinote:///private'),tab('https://user:pw@example.org/')],
  pinned:[{title:'Project',children:[{title:'Books',orientation:'horizontal',weights:[.25,.25,.5],focus:2,children:[
    tab('https://example.org/books?secret=word#fragment'),tab('https://example.org/private/one'),tab('https://example.org/new')]}]}],
  today:[tab('https://intranet/'),tab('https://127.0.0.1/'),tab('https://example.org/'+encodeURIComponent('user@example.org'))]};
const model=parseFile({piSpaceFormat:1,entries:[space]});
const copy=()=>selectedCopy(model,true,false);
const split=()=>copy().entries[0].pinned[0].children[0];
assert.equal(model.leaves.length,9);
assert.equal(model.leaves.filter(n=>n.selected).length,2);
assert.equal(split().orientation,'horizontal');assert.equal(split().focus,1);
assert.deepEqual(Array.from(split().weights),[.25,.5]);
assert.equal(split().children[0].link,'https://example.org/books');
assert.doesNotMatch(JSON.stringify(copy()),/profile|NEVER INCLUDE|Private page|secret=word|fragment|url\(/);
const page=recipient(copy(),'body{}');
assert.doesNotMatch(page,/<script|<img|<iframe|onclick=|javascript:|secret=word|fragment|NEVER INCLUDE/);
assert.match(page,/script-src 'none'/);assert.match(page,/&lt;script&gt;/);
assert.equal((page.match(/<a rel/g)||[]).length,2);
model.leaves[3].keepQuery=true;
assert.equal(split().children[0].link,'https://example.org/books?secret=word');
select(model.leaves[5],false);
assert.equal(split().link,'https://example.org/books?secret=word');
select(model.spaces[0],false);assert.equal(copy().entries.length,0);
select(model.spaces[0],true);assert.equal(copy().entries[0].favorites.length,0);
const masked=selectedCopy(model,true,true);
assert.doesNotMatch(JSON.stringify(masked),/Project|Books|script|Private page|secret=word/);
assert.equal(parseFile(masked).leaves.length,6);
assert.ok(inspect('https://[::1]/').caution);
for(const u of ['javascript:x','data:text/html,test','https://user:pass@x.co/','https:/bad.test','file:///tmp/a','blob:x'])assert.ok(inspect(u).blocked);
assert.throws(()=>parseFile({piSpaceFormat:2,entries:[space]}));
assert.throws(()=>parseFile({piSpaceFormat:1,entries:[{}]}));
console.log('PASS  Reader parsing, URL policy, split pruning, redaction, query consent, HTML escaping, CSP and reimport');
