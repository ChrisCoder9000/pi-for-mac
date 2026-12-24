'use strict';
// Run the exact selection expression with local markup and zero network access.
const fs = require('node:fs'), assert = require('node:assert/strict')
const engines = require(process.env.PI_PLAYWRIGHT_CORE)
const source = fs.readFileSync('Sources/Cra/UI/Settings/PiAIOrigin.swift','utf8')
const expression = source.match(/let expression = #"""\s*([\s\S]*?)\s*"""#/)[1]
async function run(name) {
  const browser = await engines[name].launch({headless:true})
  try {
    const context = await browser.newContext({offline:true})
    const page = await context.newPage()
    const requests = []
    page.on('request',req=>requests.push(req.url()))
    await page.setContent('<html><body><p id="a">Outside <strong>Selected π</strong> end</p>'+
      '<p id="b" contenteditable="true">Editor</p><p id="c" aria-hidden="true">Suppressed</p>'+
      '<p id="d" hidden>Invisible</p><p id="e">Left<span hidden>Private</span>Right</p>'+
      '<p id="f">One <em>two</em> three</p><textarea id="g">Textarea</textarea><input type="password" value="Do not copy"></body></html>')
    async function select(selector) {
      await page.evaluate(sel=>{
        document.activeElement.blur()
        const range = document.createRange(), node = document.querySelector(sel)
        range.selectNodeContents(node)
        const s = getSelection()
        s.removeAllRanges()
        s.addRange(range)
      },selector)
      return page.evaluate(expression)
    }
    assert.equal(await page.evaluate(expression),'')
    assert.equal(await select('#a strong'),'Selected π')
    assert.equal(await select('#b'),'')
    assert.equal(await select('#c'),'')
    assert.equal(await select('#d'),'')
    assert.equal(await select('#e'),'LeftRight')
    assert.equal(await select('#f'),'One two three')
    for(const control of ['#g','input']){
      await page.evaluate(sel=>{const el=document.querySelector(sel); el.focus(); el.select()},control)
      assert.equal(await page.evaluate(expression),'')
    }
    await page.evaluate(()=>document.getElementById('a').textContent='w'.repeat(32001))
    assert.equal(await select('#a'),'')
    assert.deepEqual(requests,[])
    console.log('PASS S30 '+name+' visible range, formatting, hidden text, editable, password, oversized and empty selection. No network requests.')
  } finally { await browser.close() }
}
(async()=>{for(const name of ['chromium','webkit']) await run(name)})().catch(err=>{console.error(err); process.exitCode=1})
