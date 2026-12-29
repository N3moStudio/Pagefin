// Swift, Node and Playwright. All navigations use intercepted HTML, no sign-in or external requests.
const { webkit, chromium } = require('playwright')
const { execFileSync } = require('node:child_process')
const { mkdtempSync, writeFileSync, rmSync } = require('node:fs')
const { tmpdir } = require('node:os')
const { join } = require('node:path')
const assert = require('node:assert/strict')

function scripts() {
  const dir = mkdtempSync(join(tmpdir(), 'pagefin-view-'))
  try {
    const main = join(dir, 'main.swift')
    writeFileSync(main, [
      'import Foundation',
      'var views = ["gray": InstagramFocus(grayscale: true), "inbox": InstagramFocus(messagesOnly: true)]',
      'for item in InstagramFocus.Feature.allCases { views[item.rawValue] = InstagramFocus(hidden: [item]) }',
      'var scripts = views.compactMapValues { $0.presentationScript }',
      'scripts["reset"] = InstagramFocus().liveUpdate',
      'FileHandle.standardOutput.write(try JSONEncoder().encode(scripts))'
    ].join('\n'))
    const binary = join(dir, 'render')
    execFileSync('swiftc', ['Pagefin/Core/InstagramFocus.swift', 'Pagefin/Core/InstagramPresentation.swift',
      'Pagefin/Core/PrivateWebPolicy.swift', main, '-o', binary], {cwd: join(__dirname, '..')})
    return JSON.parse(execFileSync(binary))
  } finally {
    rmSync(dir, { recursive: true, force: true })
  }
}

const fixture = [
  '<!DOCTYPE html><meta name="viewport" content="width=device-width"><nav>',
  '<a href="/" id="home">Home</a><a href="/reels/" id="reels">Reels</a>',
  '<a href="/direct/inbox/" id="inbox">Inbox</a></nav>',
  '<main><div aria-label="Stories" id="stories">Stories</div>',
  '<article id="post">Ordinary post <a href="/p/example/liked_by/" id="likes">24 likes</a>',
  '<span role="button" id="comments">View all 5 comments</span><button id="reply">Comment</button></article>',
  '<article id="suggested"><header><span>Suggested for you</span></header>Test</article>',
  '<article id="caption"><p>Suggested for you</p></article>',
  '<input id="search" type="search"><div role="grid" id="grid">Explore</div></main>'
].join('')

async function check(engine, executablePath, variants) {
  const browser = await engine.launch(executablePath ? { executablePath } : {})
  try {
    await checkLiveUpdates(browser, variants, engine.name())
    for (const [kind, script] of Object.entries(variants)) {
      if (kind === 'reset') continue
      const page = await browser.newPage({ isMobile: true, serviceWorkers: 'block' })
      const errors = []
      page.on('pageerror', err => errors.push(err.message))
      await page.route('**/*', route => route.fulfill({ contentType: 'text/html', body: fixture }))
      await page.addInitScript({content: script})
      const url = 'https://www.instagram.com/'
      const go = path => page.goto(url + path, {timeout: 5000})
      const visible = async (id, expected) => {
        assert.equal(await page.locator('#' + id).isVisible(), expected, engine.name() + ': ' + kind + ' / ' + id)
      }
      if (kind === 'inbox' || kind === 'Home feed') {
        await go('direct/inbox/')
        await visible('inbox', true)
        await visible('home', false)
        await visible('reels', kind !== 'inbox')
        if (kind === 'inbox') {
          await page.evaluate(() => {
            history.pushState({}, '', '/p/example/')
            document.body.appendChild(document.createElement('section'))
          })
          await page.waitForURL(url + 'direct/inbox/', {timeout: 5000})
        }
        await go('accounts/login/')
        assert.match(page.url(), /accounts\/login/)
      } else if (kind === 'Explore grid') {
        await go('explore/')
        await visible('grid', false)
        await visible('search', true)
        await page.evaluate(() => {
          history.pushState({}, '', '/someprofile/')
          document.body.appendChild(document.createElement('section'))
        })
        await visible('grid', true)
      } else {
        await go('')
        await visible('reels', kind !== 'Reels')
        await visible('stories', kind !== 'Stories')
        await visible('likes', kind !== 'Like and comment counts')
        await visible('comments', kind !== 'Like and comment counts')
        await visible('reply', true)
        await visible('post', true)
        await visible('suggested', kind !== 'Suggested posts')
        await visible('caption', true)
        await visible('inbox', true)
        const filtered = await page.evaluate(() => getComputedStyle(document.documentElement).filter !== 'none')
        assert.equal(filtered, kind === 'gray')
        if (kind === 'Suggested posts') {
          await page.evaluate(() => {
            const item = document.createElement('article')
            item.id = 'dynamic'
            item.innerHTML = '<header><span>Suggested post</span></header>'
            document.querySelector('main').append(item)
          })
          await page.locator('#dynamic').waitFor({state: 'hidden', timeout: 2500})
          await go('direct/t/sample/')
          await visible('suggested', true)
        }
      }
      await page.goto('https://www.facebook.com/login/')
      await visible('reels', true)
      await visible('suggested', true)
      assert.deepEqual(errors, [])
      await page.close()
      console.log(engine.name(), 'passed', kind)
    }
  } finally {
    await browser.close()
  }
}

// Only synthetic markup, with every page request intercepted. Count the work
// for one post receiving many distinct changes within the same display frame.
async function checkLiveUpdates(browser, scripts, engine) {
  const page = await browser.newPage({isMobile: true, serviceWorkers: 'block'})
  let loads = 0
  await page.route('**/*', route => {
    if (route.request().isNavigationRequest()) loads++
    return route.fulfill({contentType: 'text/html', body: fixture})
  })
  await page.goto('https://www.instagram.com/')
  await page.fill('#search', 'draft still here')
  await page.evaluate(scripts['Like and comment counts'])
  const reads = await page.evaluate(async () => {
    const post = document.querySelector('#post')
    const query = post.querySelectorAll.bind(post)
    let reads = 0
    post.querySelectorAll = selector => { reads++; return query(selector) }
    for (let i = 0; i < 64; ++i) {
      post.append(document.createElement('div'))
      await Promise.resolve()
    }
    await new Promise(done => requestAnimationFrame(() => requestAnimationFrame(done)))
    return reads
  })
  console.log(engine, 'post checks for 64 mutations:', reads)
  assert.equal(reads, 1)
  await page.evaluate(() => { document.querySelector('#comments').firstChild.data = 'Reply' })
  await page.locator('#comments').waitFor({state:'visible',timeout:2500})
  for (const key of ['Reels', 'Suggested posts', 'Like and comment counts', 'gray']) {
    await page.evaluate(scripts[key])
    assert.equal(await page.evaluate(() => document.adoptedStyleSheets.length), 1)
    assert.equal(await page.locator('#reels').isVisible(), key !== 'Reels')
  }
  await page.evaluate(scripts['Like and comment counts'])
  await page.evaluate(() => {
    history.pushState({}, '', '/direct/t/sample/')
    document.body.append(document.createElement('section'))
  })
  assert.equal(await page.locator('#likes').isVisible(), true)
  await page.evaluate(scripts.reset)
  assert.equal(await page.evaluate(() => document.adoptedStyleSheets.length), 0)
  assert.equal(await page.evaluate(() => document.querySelectorAll('[data-pf-count],[data-pf-page],[data-pf-suggested]').length), 0)
  assert.equal(await page.locator('#search').inputValue(), 'draft still here')
  assert.equal(loads, 1)
  await page.close()
}

async function main() {
  const variants = scripts()
  assert.equal(Object.keys(variants).length, 9)
  await check(webkit, process.env.WEBKIT_PATH, variants)
  await check(chromium, process.env.CHROMIUM_PATH, variants)
}
main().catch(error => { console.error(error); process.exitCode = 1 })
