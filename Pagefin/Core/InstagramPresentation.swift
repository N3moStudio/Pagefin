import Foundation

extension InstagramFocus {
    /// The per-document cleanup handle lives only in WebKit's isolated client world.
    static let resetPresentation = "globalThis.__pagefinReset?.();"

    var liveUpdate: String { presentationScript ?? Self.resetPresentation }

    /// Runs in WebKit's isolated client world. No bridge, network requests,
    /// credential access, persistence, analytics or inspection of conversations.
    var presentationScript: String? {
        let options = effective
        guard !options.isEmpty || grayscale else { return nil }
        var rules: [String] = []
        if grayscale {
            rules.append("html { filter: grayscale(1) !important }")
        }
        if options.contains(.home) {
            rules.append(
                """
                [data-pf-page="home"] main :is(article, [role="feed"]),
                :is(nav, [role="navigation"], header) a[href="/"],
                a[href="/"]:has(svg[aria-label="Home" i]) { display:none !important }
                """)
        }
        if options.contains(.stories) {
            rules.append(
                """
                a:is([href^="/stories/"], [href^="https://www.instagram.com/stories/"]),
                [data-pf-page="home"] :is([aria-label="Stories" i], ul:has(a[href^="/stories/"]))
                { display:none !important }
                """)
        }
        if options.contains(.reels) {
            rules.append(
                """
                a:is([href^="/reels/"], [href="/reels"], [href^="/reel/"], [href^="https://www.instagram.com/reel/"]),
                a:has(svg[aria-label="Reels" i]),
                [data-pf-page="home"] article:has(a[href^="/reel/"]) { display:none !important }
                """)
        }
        if options.contains(.explore) {
            rules.append(
                """
                [data-pf-page="explore"] main :is([role="grid"], a[href^="/p/"], a[href^="/reel/"])
                { display:none !important }
                """)
        }
        if options.contains(.counts) {
            rules.append(
                """
                [data-pf-page="home"] article :is(a[href$="/liked_by/"], [aria-label$=" likes" i], [aria-label$=" comments" i]),
                :is([data-pf-page="home"],[data-pf-page="post"]) [data-pf-count] { display:none !important }
                """)
        }
        if options.contains(.suggestions) {
            rules.append(
                """
                [data-pf-page="home"] :is(article[aria-label="Suggested for you" i], article[data-pf-suggested],
                article:has([aria-label="Suggested for you" i]), [aria-label="Suggested posts" i])
                { display:none !important }
                """)
        }
        if messagesOnly {
            rules.append(
                """
                [data-pf-page="direct"] :is(nav, [role="navigation"]) a:not([href^="/direct/"]),
                [data-pf-page="direct"] a:has(svg:is([aria-label="Explore" i], [aria-label="Search" i], [aria-label="New post" i]))
                { display:none !important }
                """)
        }
        let css = rules.joined(separator: "\n")
        return Self.resetPresentation + "\n" + #"""
            (() => {
              if (location.protocol !== 'https:' ||
                  !['www.instagram.com', 'instagram.com', 'm.instagram.com'].includes(location.hostname)) return;
              const sheet = new CSSStyleSheet();
              sheet.replaceSync(\#(String(reflecting: css)));
              document.adoptedStyleSheets = [...document.adoptedStyleSheets, sheet];
              const removeSheet = () => {
                document.adoptedStyleSheets = document.adoptedStyleSheets.filter(s => s !== sheet);
                delete globalThis.__pagefinReset;
              };
              globalThis.__pagefinReset = removeSheet;
              if (\#(options.isEmpty)) return;
              const inboxOnly = \#(messagesOnly);
              const suggestions = \#(options.contains(.suggestions));
              const counts = \#(options.contains(.counts));
              const hideReels = \#(options.contains(.reels));
              const hideStories = \#(options.contains(.stories));
              const hideHome = \#(options.contains(.home));
              const auth = /^\/(accounts|challenge|auth_platform|oauth|two_factor|checkpoint|privacy|consent|login|web|emails|terms)(\/|$)/i;
              const direct = /^\/direct(\/|$)/i;
              function blocked(path) {
                if (direct.test(path) || auth.test(path)) return false;
                return inboxOnly || (hideHome && path === '/') ||
                  (hideReels && /^\/reels?(\/|$)/i.test(path)) ||
                  (hideStories && /^\/stories(\/|$)/i.test(path));
              }
              function preventHiddenLink(event) {
                const link = event.target.closest?.('a[href]');
                if (link && link.origin === location.origin && blocked(link.pathname)) {
                  event.preventDefault();
                  event.stopImmediatePropagation();
                }
              }
              document.addEventListener('click', preventHiddenLink, true);
              // On WebKit versions with the Navigation API, no mutation
              // observation is needed in chats, stories or sign-in screens.
              const navigationEvents = typeof window.navigation?.addEventListener === 'function';
              const dirty = new Set();
              let pending = 0;
              let path, inspectArticles = false;
              function route() {
                if (!document.documentElement || path === location.pathname) return;
                path = location.pathname;
                const page = path === '/' ? 'home' : direct.test(path) ? 'direct' :
                  /^\/explore\/?$/i.test(path) ? 'explore' : /^\/p\//i.test(path) ? 'post' : 'other';
                document.documentElement.dataset.pfPage = page;
                dirty.clear();
                inspectArticles = ((counts || suggestions) && page === 'home') || (counts && page === 'post');
                observer.disconnect();
                if (inspectArticles || !navigationEvents) {
                  observer.observe(document, {childList: true, subtree: true, characterData: inspectArticles});
                }
                if (blocked(path)) {
                  inspectArticles = false;
                  location.replace('/direct/inbox/');
                } else if (inspectArticles) {
                  document.querySelectorAll('article').forEach(mark);
                }
              }
              // Classify only public UI labels in rendered post controls. Never
              // walk the message list, login fields, captions or user profiles.
              function mark(article) {
                if (suggestions && path === '/') {
                  const labels = article.querySelectorAll('header span, header div[dir="auto"], [role="heading"]');
                  article.toggleAttribute('data-pf-suggested', Array.from(labels).some(el =>
                    el.childElementCount === 0 && /^suggested (for you|post)$/i.test(el.textContent.trim())));
                }
                if (counts) {
                  article.querySelectorAll('a[href*="/comments/"], span[role="button"], [role="button"] > span, a[href^="/p/"] > span').forEach(el => {
                    el.toggleAttribute('data-pf-count', el.childElementCount === 0 &&
                      /^(view all )?[\d,.\s]+[km]?\s+(likes?|comments?)$/i.test(el.textContent.trim()));
                  });
                }
              }
              function flush() {
                pending = 0;
                route();
                if (inspectArticles) dirty.forEach(article => {
                  if (article.isConnected) mark(article);
                });
                dirty.clear();
              }
              const observer = new MutationObserver(changes => {
                route();
                if (!inspectArticles) return;
                for (const change of changes) {
                  const target = change.target.nodeType === 1 ? change.target : change.target.parentElement;
                  const article = target?.closest('article');
                  if (article) dirty.add(article);
                  else for (const node of change.addedNodes) {
                    if (node.nodeType !== 1) continue;
                    if (node.matches('article')) dirty.add(node);
                    else node.querySelectorAll('article').forEach(item => dirty.add(item));
                  }
                }
                if (dirty.size && !pending) pending = requestAnimationFrame(flush);
              });
              if (navigationEvents) navigation.addEventListener('currententrychange', route);
              // At document start the root element might not exist yet.
              if (!document.documentElement) observer.observe(document, {childList: true});
              addEventListener('popstate', route);
              addEventListener('pageshow', route);
              globalThis.__pagefinReset = () => {
                observer.disconnect();
                if (pending) cancelAnimationFrame(pending);
                dirty.clear();
                if (navigationEvents) navigation.removeEventListener('currententrychange', route);
                removeEventListener('popstate', route);
                removeEventListener('pageshow', route);
                document.removeEventListener('click', preventHiddenLink, true);
                document.documentElement?.removeAttribute('data-pf-page');
                document.querySelectorAll('[data-pf-count],[data-pf-suggested]').forEach(item => {
                  item.removeAttribute('data-pf-count');
                  item.removeAttribute('data-pf-suggested');
                });
                removeSheet();
              };
              route();
            })();
            """#
    }
}

extension InstagramFocus {
    /// Only observe the element involved in a playback or user action. Never
    /// enumerate the chat, read media sources, or send links back to Swift.
    var directMediaScript: String {
        #"""
        (() => {
          globalThis.__pagefinStopMedia?.();
          if (location.protocol !== 'https:' ||
              !['www.instagram.com', 'instagram.com', 'm.instagram.com'].includes(location.hostname)) return;
          const direct = () => /^\/direct\/t\/[^/]+/i.test(location.pathname);
          const events = new AbortController();
          const options = {capture: true, signal: events.signal};
          let playing;
          function inline(event) {
            const clip = event.target;
            if (!(clip instanceof HTMLVideoElement) || !direct()) return;
            if (!clip.playsInline) clip.playsInline = true;
            if (event.type !== 'play') return;
            const prior = playing?.deref();
            if (prior && prior !== clip && !prior.paused) prior.pause();
            playing = new WeakRef(clip);
          }
          document.addEventListener('pointerdown', inline, options);
          document.addEventListener('play', inline, options);
          addEventListener('pagehide', () => { playing = undefined; }, options);
          // A shared post can be a nested preview inside an SPA feed link.
          // Use that link's exact permalink, including carousel position.
          function openShared(event) {
            if (!event.isTrusted || event.defaultPrevented || event.button !== 0 || !direct() ||
                event.metaKey || event.ctrlKey || event.shiftKey || event.altKey) return;
            const node = event.target;
            if (node.closest?.('button, input, textarea, [contenteditable="true"], [download]')) return;
            const link = node.closest?.('a[href]');
            if (!link || link.origin !== location.origin || link.username || link.password) return;
            const match = /^\/(reels?|p)\/[A-Za-z0-9_-]+\/?$/i.exec(link.pathname);
            if (!match || (\#(effective.contains(.reels)) && match[1].toLowerCase() !== 'p')) return;
            event.preventDefault();
            event.stopImmediatePropagation();
            location.assign(link.href);
          }
          if (!\#(messagesOnly)) addEventListener('click', openShared, options);
          globalThis.__pagefinStopMedia = () => {
            events.abort();
            playing = undefined;
            delete globalThis.__pagefinStopMedia;
          };
        })();
        """#
    }

    var webUpdate: String { liveUpdate + "\n" + directMediaScript }
}

/// Playback rate applies to a single open viewer. Only a playing video is
/// referenced, and only weakly. No DOM scan, timer or media URL is needed.
enum SharedPostSpeed: String, CaseIterable {
    case slower = "0.75", normal = "1", brisk = "1.25", fast = "1.5", double = "2"
    var label: String { rawValue + "×" }
    var update: String { "globalThis.__pagefinSpeed?.(\(rawValue));" }

    var script: String {
        #"""
        (() => {
          if (location.protocol !== 'https:' ||
              !['www.instagram.com','instagram.com','m.instagram.com'].includes(location.hostname)) return;
          const isPost = () => /^\/(p|reels?)\/[a-z0-9_-]+\/?$/i.test(location.pathname);
          let speed = \#(rawValue);
          let current;
          const apply = clip => {
            if (clip?.isConnected && isPost() && clip.playbackRate !== speed) clip.playbackRate = speed;
          };
          globalThis.__pagefinSpeed = value => {
            speed = value;
            apply(current?.deref());
          };
          document.addEventListener('play', event => {
            const clip = event.target;
            if (!(clip instanceof HTMLVideoElement) || !isPost()) return;
            const previous = current?.deref();
            if (previous && previous !== clip && !previous.paused) previous.pause();
            current = new WeakRef(clip);
            apply(clip);
          }, true);
          addEventListener('pagehide', () => { current = undefined; });
        })();
        """#
    }
}
