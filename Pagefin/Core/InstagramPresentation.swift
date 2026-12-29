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
              observer.observe(document, {childList: true, subtree: true, characterData: counts || suggestions});
              addEventListener('popstate', route);
              addEventListener('pageshow', route);
              globalThis.__pagefinReset = () => {
                observer.disconnect();
                if (pending) cancelAnimationFrame(pending);
                dirty.clear();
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
