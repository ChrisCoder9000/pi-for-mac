'use strict';
// Run with run.sh --offline-viewers. The Swift harness creates both files
// through the real review action, then edits the originals before this runs.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const {pathToFileURL} = require('node:url');
const {chromium, webkit} = require('playwright-core');

const folder = process.argv[2];
const results = [];

async function check(browser, engine, kind, width) {
  const local = pathToFileURL(path.join(folder, kind + '.html')).href;
  const context = await browser.newContext({
    viewport: {width, height: width === 320 ? 568 : 844},
    isMobile: width < 500,
    offline: true,
    serviceWorkers: 'block'
  });
  const errors = [];
  try {
    context.on('request', request => {
      if (request.url() !== local && !request.url().startsWith('data:image/png;base64,')) {
        errors.push('Unexpected request ' + request.url());
      }
    });
    await context.route(/^https?:/, route => {
      errors.push('Remote resource ' + route.request().url());
      return route.abort();
    });
    const page = await context.newPage();
    page.setDefaultTimeout(10000);
    page.on('pageerror', e => errors.push(e.message));
    page.on('websocket', () => errors.push('Unexpected WebSocket'));
    await page.goto(local);
    assert.equal(page.url(), local);
    assert.equal(await page.locator('h1').textContent(), 'Review');
    assert.equal(await page.locator('small').textContent(), 'π · ' + kind + ' snapshot');
    assert.equal(await page.locator('pre').textContent(),
      'Edited π · ' + kind + '\n<img src="https://example.invalid/inert.png">\n' + 'local'.repeat(21));
    assert.equal(await page.locator('script, a, frame, iframe, object, embed, link, form, video, audio').count(), 0);
    assert.equal(await page.locator('img').count(), 1);
    const image = page.getByRole('img', {name: 'Public alt · ' + kind + ' “blue & amber”', exact: true});
    assert.ok(await image.isVisible());
    const geometry = await image.evaluate(async img => {
      await img.decode();
      await document.fonts.ready;
      if (!img.src.startsWith('data:image/png;base64,')) throw Error('Expected embedded PNG');
      const canvas = document.createElement('canvas');
      canvas.width = img.naturalWidth;
      canvas.height = img.naturalHeight;
      const paint = canvas.getContext('2d');
      paint.drawImage(img, 0, 0);
      const pixel = x => [...paint.getImageData(x, 105, 1, 1).data];
      const rect = img.getBoundingClientRect();
      return {
        natural: [img.naturalWidth, img.naturalHeight],
        viewport: window.innerWidth, extent: document.documentElement.scrollWidth,
        left: rect.left, right: rect.right, width: rect.width, height: rect.height,
        followsText: rect.top >= document.querySelector('pre').getBoundingClientRect().bottom,
        blue: pixel(105), amber: pixel(315)
      };
    });
    assert.deepEqual(geometry.natural, [420, 210]);
    assert.ok(geometry.blue[2] > 200 && geometry.blue[0] < 60 && geometry.blue[3] === 255);
    assert.ok(geometry.amber[0] > 230 && geometry.amber[2] < 60 && geometry.amber[3] === 255);
    assert.equal(geometry.viewport, width);
    assert.equal(geometry.extent, width);
    assert.ok(geometry.left >= 0 && geometry.right <= width && geometry.followsText);
    assert.ok(geometry.width >= Math.min(width - 80, 420) && geometry.width <= 420);
    assert.ok(Math.abs(geometry.width - 2 * geometry.height) <= 1);
    await page.screenshot({path: path.join(folder, [engine, kind, width].join('-') + '.png'), fullPage: true});
    assert.deepEqual(errors, []);
    results.push({engine, version: browser.version(), kind, width, geometry, errors});
    console.log('PASS', engine, kind, width, 'px, one static PNG, alt text and colors, no overflow or external requests');
  } finally {
    await context.close();
  }
}

(async () => {
  for (const [engine, type, executablePath] of [
    ['Chromium', chromium, process.env.PI_CHROMIUM_EXECUTABLE],
    ['WebKit', webkit, process.env.PI_WEBKIT_EXECUTABLE]
  ]) {
    const browser = await type.launch({
      headless: true, executablePath,
      args: type === chromium ? ['--disable-background-networking', '--disable-extensions', '--disable-sync'] : []
    });
    try {
      for (const kind of ['Note', 'Easel']) {
        for (const width of [320, 390, 1280]) await check(browser, engine, kind, width);
      }
    } finally {
      await browser.close();
    }
  }
  fs.writeFileSync(path.join(folder, 'offline-results.json'), JSON.stringify(results, null, 2) + '\n');
})().catch(error => {
  console.error(error);
  process.exitCode = 1;
});
