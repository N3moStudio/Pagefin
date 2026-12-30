// Swift, Node and Playwright. All navigations use intercepted HTML, no sign-in or external requests.
const { webkit, chromium } = require('playwright')
const { execFileSync } = require('node:child_process')
const { mkdtempSync, readFileSync, writeFileSync, rmSync } = require('node:fs')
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
      'scripts["media"] = InstagramFocus().webUpdate',
      'scripts["speed"] = SharedPostSpeed.brisk.script',
      'scripts["speedUpdate"] = SharedPostSpeed.double.update',
      'scripts["speedNormal"] = SharedPostSpeed.normal.update',
      'scripts["restricted"] = InstagramFocus(messagesOnly: true).webUpdate',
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

// Reproduce a feed handler opening the wrong clip. All traffic stays in the
// fixture. Exercise the actual document-start code with trusted browser taps.
async function checkDirectMedia(browser, scripts, engine) {
  const page = await browser.newPage({ isMobile: true, hasTouch: true, serviceWorkers: 'block' })
  const errors = []
  page.on('pageerror', err => errors.push(err.message))
  const origin = 'https://www.instagram.com'
  const chat = origin + '/direct/t/test/'
  const targets = ['/reel/first_1/?igsh=sample#start', '/p/second-2/?img_index=2', '/reels/third/']
  await page.route('**/*', route => route.fulfill({contentType: 'text/html', body: `
    <!DOCTYPE html><meta name="viewport" content="width=device-width">
    <style>a {display:block;padding:16px} video {width:90px;height:60px}</style>
    <main>
      ${targets.map((href, i) => '<a id="clip' + i + '" href="' + href + '"><span>shared ' + i + '</span></a>').join('')}
      <video id="one"></video><video id="two"></video>
      <a id="external" href="https://example.org/reel/other/">site</a>
      <a id="story" href="/stories/test/1/">story</a>
      <a id="generic" href="/reels/">browse</a>
      <script>
        document.addEventListener('click', event => {
          if (!event.target.closest('a')) return
          event.preventDefault()
          history.pushState({}, '', '/reel/unrelated/')
        })
      </script>
    </main>`}))
  // Reproduce the problem without the fix first.
  await page.goto(chat)
  await page.tap('#clip0 span')
  await page.waitForURL(origin + '/reel/unrelated/', {timeout: 3000})
  await page.addInitScript({content: scripts.media})
  for (const [i, href] of targets.entries()) {
    await page.goto(chat)
    await page.tap('#clip' + i + ' span')
    await page.waitForURL(origin + href, {timeout: 4000})
    assert.equal(page.url(), origin + href)
    await page.goBack()
    assert.equal(page.url(), chat)
  }
  // Keep the inline player on the tapped element, with no first-video lookup.
  await page.tap('#two')
  assert.deepEqual(await page.evaluate(() => [one.playsInline, two.playsInline]), [false, true])
  await page.evaluate(scripts.media)
  const pauses = await page.evaluate(() => {
    const previous = document.querySelector('#one')
    let count = 0
    Object.defineProperty(previous, 'paused', {value: false})
    previous.pause = () => { count++ }
    previous.dispatchEvent(new Event('play'))
    document.querySelector('#two').dispatchEvent(new Event('play'))
    return count
  })
  assert.equal(pauses, 1)
  for (const id of ['story', 'external', 'generic']) {
    await page.goto(chat)
    await page.tap('#' + id)
    assert.equal(page.url(), origin + '/reel/unrelated/')
  }
  await page.goto(origin + '/')
  await page.tap('#clip0 span')
  assert.equal(page.url(), origin + '/reel/unrelated/')
  await page.goto(chat)
  await page.evaluate(scripts.restricted)
  await page.tap('#clip1 span')
  assert.equal(page.url(), chat)
  await page.evaluate(scripts.media)
  await page.tap('#clip1 span')
  await page.waitForURL(origin + targets[1], {timeout: 4000})
  assert.deepEqual(errors, [])
  await page.close()
  console.log(engine, 'passed shared DM targets, back, inline selection, filters and unaffected links')
}

// Exercise live DM and Story updates without timing the network. Count only
// MutationObserver callbacks created by the filters in the controlled fixture.
async function checkIdleFilters(browser, scripts, engine) {
  const page = await browser.newPage({isMobile: true, serviceWorkers: 'block'})
  await page.route('**/*', route => route.fulfill({contentType: 'text/html', body: fixture}))
  await page.goto('https://www.instagram.com/direct/t/sample/')
  await page.evaluate(() => {
    window.pfCallbacks = 0
    const NativeObserver = window.MutationObserver
    window.MutationObserver = class extends NativeObserver {
      constructor(callback) {
        super((...args) => { window.pfCallbacks++; callback(...args) })
      }
    }
  })
  await page.evaluate(scripts['Like and comment counts'])
  for (const path of ['/direct/t/sample/', '/stories/demo/32/']) {
    const metric = await page.evaluate(async path => {
      history.pushState({}, '', path)
      const article = document.querySelector('#post')
      article.append(document.createElement('div'))
      await new Promise(resolve => requestAnimationFrame(resolve))
      window.pfCallbacks = 0
      for (let i = 0; i < 64; i++) {
        article.append(document.createElement('span'))
        await Promise.resolve()
      }
      return { count: window.pfCallbacks, navigation: !!window.navigation?.addEventListener }
    }, path)
    console.log(engine, path, 'callbacks per 64 changes:', metric.count)
    if (metric.navigation) assert.equal(metric.count, 0)
  }
  // Re-enable the observer when the feed is visible again.
  await page.evaluate(() => {
    history.pushState({}, '', '/')
    document.body.append(document.createElement('div'))
  })
  assert.equal(await page.locator('#comments').isVisible(), false)
  await page.evaluate(() => { document.querySelector('#comments').firstChild.data = 'Reply' })
  await page.locator('#comments').waitFor({state: 'visible', timeout: 2500})
  await page.close()
}

// Only a playing HTML video on a single post should receive the selected
// speed. A Story, a chat and a different site's login must be untouched.
async function checkSharedSpeed(browser, scripts, engine) {
  const page = await browser.newPage({isMobile: true, serviceWorkers: 'block'})
  const errors = []
  page.on('pageerror', error => errors.push(error.message))
  await page.route('**/*', route => route.fulfill({contentType: 'text/html',
    body: '<video id="one" playsinline></video><video id="two" playsinline></video>'}))
  await page.addInitScript({content: scripts.speed})
  const play = id => page.evaluate(id => document.getElementById(id).dispatchEvent(new Event('play')), id)
  const rates = () => page.evaluate(() => [one.playbackRate, two.playbackRate])
  const origin = 'https://www.instagram.com'
  await page.goto(origin + '/reel/1/')
  await play('two')
  assert.deepEqual(await rates(), [1, 1.25])
  await page.evaluate(scripts.speedUpdate)
  assert.deepEqual(await rates(), [1, 2])
  await play('one')
  await page.evaluate(scripts.speedNormal)
  assert.deepEqual(await rates(), [1, 2])
  for (const url of [origin + '/stories/name/3/', origin + '/direct/t/test/', 'https://www.facebook.com/p/test/']) {
    await page.goto(url)
    await play('two')
    await page.evaluate(scripts.speedUpdate)
    assert.deepEqual(await rates(), [1, 1])
  }
  assert.deepEqual(errors, [])
  await page.close()
  console.log(engine, 'passed viewer speed changes, active video selection and route isolation')
}

// Real decoded H.264 frames in an isolated browser. Neither clips nor
// navigation ever leave the process. Check release of the previous player.
async function checkPlayback(browser, scripts, engine) {
  const page = await browser.newPage({isMobile: true, hasTouch: true, serviceWorkers: 'block'})
  const markup = [0, 1].map(i => {
    const file = join(__dirname, '..', 'design', 'shared-posts', 'clip' + i + '.mp4')
    return '<video id="v' + i + '" width="150" playsinline muted src="data:video/mp4;base64,' +
      readFileSync(file).toString('base64') + '"></video>'
  }).join('')
  await page.route('**/*', route => route.fulfill({contentType:'text/html', body: markup}))
  await page.addInitScript({content: scripts.media})
  await page.addInitScript({content: scripts.speed})
  for (const path of ['/direct/t/sample/', '/reel/sample/']) {
    await page.goto('https://www.instagram.com' + path, {waitUntil:'domcontentloaded'})
    await page.evaluate(() => v0.play())
    await page.waitForFunction(() => v0.currentTime > 0.1, null, {timeout: 6000})
    await page.evaluate(() => v1.play())
    await page.waitForFunction(() => v1.currentTime > 0.1, null, {timeout: 6000})
    await page.evaluate(scripts.speedUpdate)
    const rates = await page.evaluate(() => [v0.paused, v1.paused, v0.playbackRate, v1.playbackRate])
    assert.deepEqual(rates, path.startsWith('/direct') ? [true, false, 1, 1] : [true, false, 1.25, 2])
    console.log(engine, path, 'played both MP4s and stopped the first, active speed', rates[3])
  }
  await page.close()
}

// Exercise the separate interactive preview on narrow touch layouts.
async function checkDemo(browser, engine) {
  const root = join(__dirname, '..', 'design')
  const page = await browser.newPage({
    viewport: engine === 'webkit' ? {width: 390, height: 844} : {width: 320, height: 675},
    isMobile: true, hasTouch: true, serviceWorkers: 'block'
  })
  page.setDefaultTimeout(6000)
  const errors = []
  page.on('pageerror', error => errors.push(error.message))
  await page.route('**/*', route => {
    // WebKit exposes internal media blobs to Playwright as requests.
    if (/^(blob|data):/.test(route.request().url())) return route.continue()
    errors.push('Unexpected request from demo ' + route.request().url().slice(0, 36))
    return route.abort()
  })
  const html = readFileSync(join(root, 'private-web-demo.html'), 'utf8').replace(
    /shared-posts\/(clip[01]\.mp4|poster[01]\.jpg)/g, file => {
      const type = file.endsWith('.mp4') ? 'video/mp4' : 'image/jpeg'
      return 'data:' + type + ';base64,' + readFileSync(join(root, file)).toString('base64')
    })
  await page.setContent(html)
  assert.ok(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth))
  await page.fill('#draft', 'Sample draft')
  for (const [i, name] of ['Sunset sail', 'Night train'].entries()) {
    await page.tap('[data-clip="' + i + '"]')
    await page.waitForFunction(() => player.currentTime > 0.1)
    assert.equal(await page.innerText('#clipName'), name)
    assert.equal(await page.evaluate(() => player.playbackRate), 1)
    await page.selectOption('#rate', '2')
    assert.equal(await page.evaluate(() => player.playbackRate), 2)
    await page.tap('#return')
    assert.equal(await page.inputValue('#draft'), 'Sample draft')
    assert.ok(await page.evaluate(() => player.paused && !player.hasAttribute('src')))
  }
  assert.deepEqual(errors, [])
  await page.close()
  console.log(engine, 'passed narrow demo layout, both clips, speed reset and return to draft')
}

async function check(engine, executablePath, variants) {
  const browser = await engine.launch(executablePath ? { executablePath } : {})
  try {
    await checkDemo(browser, engine.name())
    await checkPlayback(browser, variants, engine.name())
    await checkSharedSpeed(browser, variants, engine.name())
    await checkDirectMedia(browser, variants, engine.name())
    await checkIdleFilters(browser, variants, engine.name())
    await checkLiveUpdates(browser, variants, engine.name())
    for (const [kind, script] of Object.entries(variants)) {
      if (kind.startsWith('speed') || ['reset', 'media', 'restricted'].includes(kind)) continue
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
  assert.equal(Object.keys(variants).length, 14)
  await check(webkit, process.env.WEBKIT_PATH, variants)
  await check(chromium, process.env.CHROMIUM_PATH, variants)
}
main().catch(error => { console.error(error); process.exitCode = 1 })
