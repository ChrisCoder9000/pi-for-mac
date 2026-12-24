'use strict';
// Run only against the synthetic gallery created by Checks.swift. The two
// test browsers run headlessly with disposable profiles and disabled networking.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const {pathToFileURL} = require('node:url');
const engines = require(process.env.PI_PLAYWRIGHT_CORE || 'playwright-core');
const root = path.resolve(process.argv[2]);
const start = pathToFileURL(path.join(root, 'index.html')).href;
assert.match(fs.readFileSync(path.join(root,'index.html'),'utf8'), /Pi π &lt;script&gt;/);
async function exercise(name) {
    const browser = await engines[name].launch({headless:true, ...(name === 'chromium' ? {args:['--disable-background-networking','--disable-component-update','--host-resolver-rules=MAP * ~NOTFOUND']} : {})});
    try {
        const ctx = await browser.newContext({offline:true,serviceWorkers:'block'});
        const requests = [], errors = [];
        ctx.on('request',req=>{ if (!req.url().startsWith(pathToFileURL(root).href + '/')) requests.push(req.url()); });
        await ctx.route('**/*', route=>route.request().url().startsWith(pathToFileURL(root).href+'/') ? route.continue() : route.abort('blockedbyclient'));
        const page = await ctx.newPage();
        page.setDefaultTimeout(5000);
        page.on('pageerror', err=>errors.push(err.message));
        page.on('dialog', async d=>{errors.push(d.message()); await d.dismiss();});
        for (const width of [412,1400]) {
            await page.setViewportSize({width,height:900});
            await page.goto(start);
            assert.equal(await page.locator('section a').count(),2);
            assert.equal(await page.locator('strong').count(),2);
            assert.equal(await page.locator('script').count(),0);
            for (const i of [1,2]) {
                await page.locator('section a').nth(i-1).click();
                await page.waitForURL('**/easel-'+i+'.html');
                await page.locator('img').scrollIntoViewIfNeeded();
                await page.waitForFunction(()=>document.querySelector('img')?.naturalWidth>100);
                assert.equal(await page.locator('strong').count(), i === 1 ? 0 : 2);
                assert.equal(await page.locator('[download]').getAttribute('href'), 'easel-'+i+'.png');
                await page.locator('summary').click();
                assert.equal(await page.locator('ol li').count(),5);
                assert.match(await page.locator('ol').innerText(),/Image description <a href='x'>/);
                assert.equal(await page.locator('script,iframe,object').count(),0);
                assert.equal(await page.evaluate(()=>document.documentElement.scrollWidth <= window.innerWidth),true);
                await page.getByText('All Easels',{exact:true}).click();
                await page.waitForURL(start);
            }
            console.log('PASS C17 •',name, browser.version(),width,'px • open index, both pages, alt text and warnings, return to index');
        }
        assert.deepEqual(errors,[]);
        assert.deepEqual(requests,[]);
        console.log('PASS C17 •',name,'no requests outside the synthetic export and no script execution');
    } finally { await browser.close(); }
}
(async()=>{for(const n of ['chromium','webkit']) await exercise(n);})().catch(err=>{console.error(err.message);process.exitCode=1;});
