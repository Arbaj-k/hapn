const path = require('node:path');
const { pathToFileURL } = require('node:url');
const { chromium } = require('playwright');
const assert = require('node:assert/strict');

(async () => {
  const browser = await chromium.launch({ headless: true });
  try {
    const page = await browser.newPage();
    await page.goto(pathToFileURL(path.resolve('chat/index.html')).href, { waitUntil: 'domcontentloaded' });
    for (const width of [320, 360, 390, 520, 768, 1024]) {
      await page.setViewportSize({ width, height: 900 });
      await page.waitForTimeout(50);
      const state = await page.evaluate(() => {
        const nav = document.querySelector('header .nav');
        const links = [...nav.querySelectorAll('a')];
        return {
          viewport: window.innerWidth,
          documentWidth: document.documentElement.scrollWidth,
          navClientWidth: nav.clientWidth,
          navScrollWidth: nav.scrollWidth,
          links: links.map(a => ({
            href: a.getAttribute('href'),
            display: getComputedStyle(a).display,
            visibility: getComputedStyle(a).visibility
          }))
        };
      });
      assert.ok(state.documentWidth <= width + 1, 'Horizontal page overflow at ' + width + 'px: ' + state.documentWidth);
      assert.equal(state.links.length, 5, 'Expected five primary links at ' + width + 'px');
      assert.ok(state.links.every(a => a.display !== 'none' && a.visibility !== 'hidden'), 'A primary link is hidden at ' + width + 'px');
      assert.deepEqual(state.links.map(a => a.href), ['/', '/events/', '/fests/', '/chat/', '/send-message/']);
      if (width <= 390) assert.ok(state.navScrollWidth >= state.navClientWidth, 'Mobile nav should fit or scroll without clipping the page');
    }
    console.log('Anonchat responsive header browser checks passed at 320, 360, 390, 520, 768 and 1024px.');
  } finally {
    await browser.close();
  }
})().catch(error => { console.error(error); process.exitCode = 1; });
