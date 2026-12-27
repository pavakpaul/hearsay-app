// Sends the main text of the page to the app. `sure` means that it is clearly
// a post or an article, not a login page or a notice.
(() => {
  const clean = (element) => {
    const copy = element.cloneNode(true);
    copy.querySelectorAll('script, style, noscript, sup.reference, button, svg').forEach((e) => e.remove());
    return copy.textContent.replace(/\s+/g, ' ').trim();
  };
  const blocks = (root) => {
    const all = [...root.querySelectorAll('h1, h2, h3, h4, p, li, blockquote, pre')]
      .filter((e) => !e.closest('nav, footer, aside, form, [role="navigation"], [role="dialog"]'))
      .filter((e) => !e.parentElement.closest('p, li, blockquote, pre'));
    return all.map(clean).filter(Boolean);
  };
  const send = (sure, parts) =>
    window.Hearsay.postMessage(JSON.stringify({ sure, text: parts.filter(Boolean).join('\n').slice(0, 500000) }));

  if (/(^|\.)reddit\.com$/.test(location.hostname)) {
    // A link to a comment: /r/name/comments/post/title-or-"comment"/comment
    const comment = location.pathname.match(/\/comments\/\w+\/[^/]+\/(\w+)/)?.[1];
    if (comment) {
      const body = document.getElementById(`t1_${comment}-comment-rtjson-content`);
      // Not the post instead: the comment may still be loading.
      if (!body) return send(false, blocks(document.body));
      const text = blocks(body);
      return send(true, text.length ? text : [clean(body)]);
    }
    const post = document.querySelector('shreddit-post');
    if (!post) return send(false, blocks(document.body));
    const body = post.querySelector('[slot="text-body"]');
    const text = body ? blocks(body) : [];
    return send(true, [post.getAttribute('post-title'), ...(text.length ? text : [body && clean(body)])]);
  }

  const size = (root) => [...root.querySelectorAll('p')].reduce((sum, p) => sum + p.textContent.length, 0);
  const root = [...document.querySelectorAll('article, main, [role="main"]')]
    .reduce((best, e) => (size(e) > size(best) ? e : best), document.createElement('div'));
  const found = size(root) > 0;
  const parts = blocks(found ? root : document.body);
  const title = document.querySelector('h1');
  if (title && !parts.includes(clean(title))) parts.unshift(clean(title));
  // Some pages, such as Hacker News, have no paragraphs at all.
  send(found && size(root) > 500, parts.length ? parts : [document.body.innerText]);
})();
