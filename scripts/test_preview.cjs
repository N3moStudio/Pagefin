// Run with Node and Playwright. These tests cover the HTML prototype only.
const { webkit, chromium } = require('playwright')
const assert = require('node:assert/strict')
const path = require('node:path')

const url = 'https://pagefin.test/preview.html'
const preview = path.resolve(__dirname, '../design/preview.html')

async function check(engine, executablePath) {
  const browser = await engine.launch(executablePath ? { executablePath } : {})
  try {
    const page = await browser.newPage({
      viewport: { width: 393, height: 852 },
      isMobile: true,
      hasTouch: true,
      reducedMotion: 'no-preference'
    })
    page.setDefaultTimeout(5000)
    const errors = []
    page.on('pageerror', error => errors.push(error.message))
    await page.route('**/*', route => {
      const target = route.request().url()
      if (target === url) return route.fulfill({ path: preview, contentType: 'text/html' })
      if (!target.endsWith('/favicon.ico')) errors.push('Unexpected request to ' + target)
      return route.abort()
    })
    await page.goto(url)
    const phone = page.locator('#phone')
    const tap = name => phone.getByRole('button', { name, exact: true }).first().tap()
    for (const tab of ['Library', 'Tools', 'Settings']) {
      await tap(tab)
      const quick = phone.locator('.quick')
      const button = await quick.boundingBox()
      const bar = await phone.locator('nav').boundingBox()
      assert.equal(await quick.innerText(), '')
      assert.equal(await quick.locator('svg').count(), 1)
      assert.equal(button.width, 60)
      assert.equal(bar.y - button.y - button.height, 14)
      await tap('Scan')
      await tap('Close camera')
      assert.equal(await phone.locator('h2').innerText(), tab)
    }

    await tap('Scan')
    for (let i = 0; i < 3; i++) await tap('Capture page')
    await tap('Review')
    await tap('View blurry page')
    await tap('Retake current page')
    await tap('Replace page')
    assert.equal(await phone.locator('.warn').count(), 0)
    await tap('Read text')
    const correction = 'Example private OCR correction'
    await phone.locator('#ocr').fill(correction)
    await tap('Word export')
    await tap('Save to Files')
    await tap('Library')
    await tap('Tools')
    await tap('Compress PDF')
    await tap('Studio agreement')
    const estimate = await phone.locator('#resultSize').innerText()
    await phone.getByRole('slider').fill('40')
    assert.notEqual(await phone.locator('#resultSize').innerText(), estimate)
    await tap('Back')
    await tap('Back')
    await tap('Extract text')
    await tap('Studio agreement')
    assert((await phone.locator('#extracted').inputValue()).includes(correction))
    await tap('Back')
    await tap('Back')

    // Intercept clipboard writes and verify the exact allowlist after editing a scan.
    await page.evaluate(() => {
      Object.defineProperty(navigator, 'clipboard', {
        configurable: true,
        value: { writeText: async text => { window.copied = text } }
      })
    })
    await tap('Settings')
    const build = await phone.locator('.aboutRow small').innerText()
    await tap('About Pagefin')
    assert.equal(await phone.locator('.quick').count(), 0)
    await tap('Copy diagnostics')
    const expected = [
      'Pagefin', 'Build — ' + build, 'Runtime — Web preview', 'Frame — 393 × 852 px',
      'Theme — Porcelain · Light', 'Surface — Liquid Glass',
      'Interface size — Ultra compact', 'Reduce motion — Off'
    ].join('\n')
    assert.equal(await page.evaluate(() => window.copied), expected)
    await page.evaluate(() => Object.defineProperty(navigator, 'clipboard', { value: undefined }))
    await tap('Copy diagnostics')
    assert.equal(await phone.locator('#manualReport').inputValue(), expected)
    assert(await phone.locator('#manualReport').isVisible())
    assert.deepEqual(errors, [])
    console.log(engine.name() + ' ' + browser.version() + ' passed')
  } finally {
    await browser.close()
  }
}

async function run() {
  await check(chromium, process.env.CHROMIUM_EXECUTABLE)
  await check(webkit, process.env.WEBKIT_EXECUTABLE)
}
run().catch(error => { console.error(error); process.exitCode = 1 })
