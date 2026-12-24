'use strict';
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const {pathToFileURL} = require('node:url');
const engines = require(process.env.PI_PLAYWRIGHT_CORE || 'playwright-core');
const root = path.resolve(process.env.HOME);
assert(root.includes('pi-share-cancel.'));
const reader = pathToFileURL(path.resolve(__dirname, '../../../resources/Pi-Space-Reader.html')).href;
const tab = (page, link) => ({page, link, children:[]});
const fixture = {piSpaceFormat: 1, entries: [{
  title:'Private group', profile: 'private-profile', favorites:[], today:[],
  pinned:[
    tab('Use this title', 'https://fixture.invalid/article?token=TEST_QUERY#PRIVATE_FRAGMENT'),
    tab('Drop this title', 'https://fixture.invalid/omit'),
    tab('Credentials', 'https://person:pass@fixture.invalid/'),
    tab('Local file', 'file:///local/never-share')
  ]
}]};

async function exercise(name) {
  const browser = await engines[name].launch({
    headless: true,
    ...(name === 'chromium' ? {args:['--disable-background-networking', '--disable-component-update',
      '--disable-sync','--host-resolver-rules=MAP * ~NOTFOUND']} : {})
  });
  const errors = [], requests = [], downloads = [];
  try {
    const context = await browser.newContext({offline:true, serviceWorkers:'block', acceptDownloads:true});
    context.on('request', req => {
      if (/^(https?|wss?|ftp):/i.test(req.url())) requests.push(req.resourceType());
    });
    await context.route('**/*', route =>
      [reader, 'about:blank'].includes(route.request().url()) || /^(blob:|data:)/.test(route.request().url())
      ? route.continue() : route.abort('blockedbyclient'));
    const page = await context.newPage();
    page.setDefaultTimeout(5000);
    page.on('download', item => downloads.push(item));
    page.on('pageerror', err => errors.push(err.message));
    await page.addInitScript(() => {
      const probe = window.probe = {clipboard:'sentinel', writes:0, network:0, blobs:0, shares:0};
      Object.defineProperty(navigator,'clipboard',{value:{
        writeText: async text => { probe.writes++; probe.clipboard = text; },
        write: async () => { probe.writes++; }
      }});
      Object.defineProperty(navigator,'share',{value:async () => { probe.shares++; }});
      Object.defineProperty(navigator,'sendBeacon',{value:() => { probe.network++; return false; }});
      document.addEventListener('copy', e => { e.preventDefault(); probe.writes++; }, true);
      const create = URL.createObjectURL.bind(URL);
      URL.createObjectURL = blob => { probe.blobs++; return create(blob); };
    });
    await page.goto(reader);
    await page.locator('#choose').setInputFiles({name:'fixture.json', mimeType:'application/json', buffer:Buffer.from(JSON.stringify(fixture))});
    await page.locator('#editor').waitFor();
    assert.match(await page.locator('#issues').innerText(),/2 blocked/);
    await page.locator('#clear').click();
    assert(await page.locator('#json').isDisabled());
    await page.locator('.tab').filter({hasText:'Use this title'}).locator('[data-node]').check();
    await page.locator('summary').filter({hasText:'Review query'}).click();
    await page.locator('[data-query]').check();
    await page.locator('#titles').uncheck();
    await page.locator('#names').check();
    const baseline = {clipboard:'sentinel',writes:0,network:0,blobs:0,shares:0};
    for (const format of ['html','json']) {
      for (const cancel of ['button', 'Escape']) {
        await page.locator('#'+format).click();
        await page.locator('dialog[open]').waitFor();
        const text = await page.locator('#review').innerText();
        assert.match(text, /TEST_QUERY/);
        assert.match(text, /Use this title/);
        assert.doesNotMatch(text,/PRIVATE_FRAGMENT|person:pass|private-profile|Drop this title|Local file|Private group/);
        assert.match(await page.locator('#explain').innerText(), /sensitive details/);
        assert.equal(await page.locator('#review a,#review img').count(),0);
        if (cancel === 'button') await page.locator('#cancel').click();
        else await page.keyboard.press('Escape');
        await page.locator('dialog').waitFor({state:'hidden'});
        await page.waitForFunction(()=>document.querySelector('#review').childElementCount === 0);
        // A later click on the hidden button must not reuse a discarded payload.
        await page.evaluate(()=>document.querySelector('#save').click());
        assert.deepEqual(await page.evaluate(()=>window.probe),baseline);
        assert.equal(downloads.length,0);
        assert.deepEqual(requests,[]);
        assert.deepEqual(errors,[]);
        console.log('PASS S12',name,format,cancel,'cleared sensitive preview. No clipboard write, share, download, blob or page request.');
      }
    }
    await page.locator('[data-query]').uncheck();
    await page.locator('#json').click();
    assert.doesNotMatch(await page.locator('#review').innerText(), /TEST_QUERY/);
    const [download] = await Promise.all([page.waitForEvent('download'),page.locator('#save').click()]);
    const destination = path.join(root,name+'.json');
    await download.saveAs(destination);
    const content = fs.readFileSync(destination,'utf8');
    assert.match(content, /Use this title/);
    assert.doesNotMatch(content,/TEST_QUERY|PRIVATE_FRAGMENT|person:pass|private-profile|Drop this title|Local file|Private group/);
    await page.locator('#reset').click();
    assert(await page.locator('#editor').isHidden());
    assert.equal(downloads.length,1);
    assert.deepEqual(await page.evaluate(()=>window.probe),{...baseline, blobs:1});
    await page.evaluate(()=>navigator.clipboard.writeText('positive control'));
    assert.equal(await page.evaluate(()=>window.probe.writes),1);
    assert.deepEqual(requests,[]);
    assert.deepEqual(errors,[]);
    console.log('PASS S12',name,'explicit download excluded the removed query, fragment, credentials and local URL. Clipboard recorder positive control passed.');
    await context.close();
  } finally { await browser.close(); }
}

(async function() {
  for (const engine of ['chromium','webkit']) await exercise(engine);
})().catch(err=>{ console.error(err); process.exitCode = 1; });
