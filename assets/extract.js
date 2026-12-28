// Gives the app the main text of the page. `sure` means that it is clearly
// a post or an article, not a login page or a notice.
(() => {
  const block = 'br, p, div, li, tr, td, th, dt, dd, pre, blockquote, h1, h2, h3, h4, h5, h6';
  const clean = (element) => {
    const copy = element.cloneNode(true);
    copy.querySelectorAll('script, style, noscript, rt, rp, sup.reference, .mw-editsection, .headerlink, button, svg').forEach((e) => e.remove());
    // Otherwise the words around them become one word.
    copy.querySelectorAll(block).forEach((e) => { e.before(' '); e.after(' '); });
    return copy.textContent.replace(/\s+/g, ' ').trim();
  };
  const aside = 'nav, footer, aside, [role="navigation"], [role="dialog"], ol.references, .refbegin, .navbox, .vector-page-toolbar, .vector-menu, .minerva__tab-container';
  // Hints above Japanese words would be read as well as the words.
  for (const e of document.querySelectorAll('rt, rp')) e.style.display = 'none';
  const linked = (e) => [...e.querySelectorAll('a')].reduce((sum, a) => sum + a.textContent.trim().length, 0);
  const blocks = (root) => {
    const inside = (e, selector) => {
      const found = e.closest(selector);
      return found && found !== root && root.contains(found) ? found : null;
    };
    // Some sites put the whole page in a form.
    const half = root.textContent.length / 2;
    const forms = new Set([...root.querySelectorAll('form')].filter((form) => form.textContent.length < half));
    const all = [...root.querySelectorAll('h1, h2, h3, h4, p, li, blockquote, pre')]
      .filter((e) => !inside(e, aside) && !forms.has(inside(e, 'form')))
      .filter((e) => !inside(e.parentElement, 'p, li, blockquote, pre'))
      // Outside of an article, lines that are only links are menus.
      .filter((e) => root !== document.body || !e.matches('p, li') || linked(e) < e.textContent.trim().length * 0.7);
    return all.map(clean).filter(Boolean);
  };
  const result = (sure, parts) => JSON.stringify({
    // While the page is still coming in, there may be more text.
    sure: sure && document.readyState !== 'loading',
    text: parts.filter(Boolean).join('\n').slice(0, 500000),
  });

  if (document.contentType === 'text/plain') {
    // Lines are often cut at a fixed length. Only empty lines end a paragraph.
    return result(true, [document.body.innerText.replace(/\r/g, '').replace(/([^\n])\n(?=[^\n])/g, '$1 ')]);
  }

  if (/(^|\.)reddit\.com$/.test(location.hostname)) {
    // A link to a comment: /r/name/comments/post/title-or-"comment"/comment
    const comment = location.pathname.match(/\/comments\/\w+\/[^/]+\/(\w+)/)?.[1];
    if (comment) {
      const body = document.getElementById(`t1_${comment}-comment-rtjson-content`);
      // Not the post instead: the comment may still be loading.
      if (!body) return result(false, blocks(document.body));
      const text = blocks(body);
      return result(true, text.length ? text : [clean(body)]);
    }
    const post = document.querySelector('shreddit-post');
    if (!post) return result(false, blocks(document.body));
    const body = post.querySelector('[slot="text-body"]');
    const text = body ? blocks(body) : [];
    return result(true, [post.getAttribute('post-title'), ...(text.length ? text : [body && clean(body)])]);
  }

  // Hacker News has the first paragraph of each comment outside of any <p>.
  if (location.hostname === 'news.ycombinator.com') {
    const all = [...document.querySelectorAll('.titleline > a, .toptext, .commtext')];
    if (all.length) return result(true, all.map((e) => e.innerText));
  }

  // Chinese and Japanese say as much with a third of the characters.
  const amount = (text) => text.length + 2 * (text.match(/[\u3040-\u30ff\u3400-\u9fff]/g) || []).length;
  const size = (root) => [...root.querySelectorAll('p')].reduce((sum, p) => sum + amount(p.textContent), 0);
  const roots = [...document.querySelectorAll('article, main, [role="main"]')];
  const most = Math.max(0, ...roots.map(size));
  // The innermost one, as <main> often has more around the article.
  const root = roots.filter((e) => size(e) > most * 0.8).at(-1) || document.createElement('div');
  // Several articles next to each other are a list, such as a front page. But
  // comments can be articles too, below a post with the title of the page.
  const others = roots.filter((e) => !e.contains(root) && !root.contains(e) && size(e) > size(root) / 2);
  const list = others.length > 1 && !root.querySelector('h1');
  const found = size(root) > 0 && !list;
  const whole = found ? root : document.body || document.documentElement;
  let parts = blocks(whole);
  // Some pages have their text outside of paragraphs. Without an article, that
  // also gives the menus, so then only if there is nothing better.
  const length = parts.reduce((sum, part) => sum + amount(part), 0);
  const all = whole.innerText || '';
  if (length < (found ? amount(all) / 4 : Math.max(200, amount(all) / 10))) {
    const links = new Set([...document.links].map((e) => e.textContent.trim()));
    const lines = all.split('\n').filter((line) => found || !links.has(line.trim())).join('\n');
    parts = [amount(lines.trim()) > 200 ? lines : all];
  }
  const title = document.querySelector('h1');
  if (title && !parts.some((part) => part.split('\n').some((line) => line.trim() === clean(title)))) parts.unshift(clean(title));
  return result(found && size(root) > 500, parts);
})();
