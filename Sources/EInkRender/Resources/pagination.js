// Pagination helpers injected into every EPUB chapter.
//
// The chapter is laid out as CSS columns exactly one page wide, so page N is the
// N-th column and turning a page is a horizontal scroll. Positions are character
// offsets into the chapter's text, which survive a change of font or page size.
(function () {
  "use strict";
  let pageWidth = 1;
  let nodes = [];   // text nodes in document order
  let starts = [];  // offset of each node's first character
  let total = 0;

  function scroller() {
    return document.scrollingElement || document.documentElement;
  }

  function indexText() {
    nodes = [];
    starts = [];
    total = 0;
    if (!document.body) return;
    const walker = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT);
    for (let node = walker.nextNode(); node; node = walker.nextNode()) {
      nodes.push(node);
      starts.push(total);
      total += node.length;
    }
  }

  function absoluteLeft(rect) {
    return rect.left + scroller().scrollLeft;
  }

  function pageOfLeft(left) {
    return Math.max(0, Math.floor((left + 1) / pageWidth));
  }

  // The page of the first character at or after (node n, index local) that has a
  // box, giving up after `budget` characters; -1 if none was found.
  function pageScanning(n, local, step, budget) {
    const range = document.createRange();
    while (n >= 0 && n < nodes.length && budget > 0) {
      const node = nodes[n];
      if (local < 0) local = node.length - 1;
      while (local >= 0 && local < node.length && budget > 0) {
        range.setStart(node, local);
        range.setEnd(node, local + 1);
        const rects = range.getClientRects();
        if (rects.length > 0 && (rects[0].width > 0 || rects[0].height > 0)) {
          return pageOfLeft(absoluteLeft(rects[0]));
        }
        local += step;
        budget--;
      }
      n += step;
      local = step > 0 ? 0 : -1;
    }
    return -1;
  }

  // The page holding the character at `offset`. Collapsed whitespace has no box,
  // so the search looks forward to the next character that has one, then
  // backward (the end of a chapter is usually whitespace), and only then falls
  // back to the enclosing element.
  function pageForOffset(offset) {
    if (nodes.length === 0) return 0;
    const target = Math.min(Math.max(offset, 0), Math.max(total - 1, 0));
    let lo = 0, hi = starts.length - 1;
    while (lo < hi) {
      const mid = (lo + hi + 1) >> 1;
      if (starts[mid] <= target) lo = mid; else hi = mid - 1;
    }
    const local = target - starts[lo];
    let page = pageScanning(lo, local, 1, 256);
    if (page < 0) page = pageScanning(lo, local, -1, 4096);
    if (page >= 0) return page;
    const parent = nodes[lo].parentElement;
    return parent ? pageOfLeft(absoluteLeft(parent.getBoundingClientRect())) : 0;
  }

  const api = {
    // Applies the stylesheet, waits for fonts and images, returns the page count.
    async prepare(css, width) {
      pageWidth = Math.max(1, width);
      let style = document.getElementById("eink-style");
      if (!style) {
        style = document.createElement("style");
        style.id = "eink-style";
        (document.head || document.documentElement).appendChild(style);
      }
      style.textContent = css;
      // Fonts and images are local (everything else is blocked), but a broken
      // file must not hold up the page: wait at most two seconds.
      const limit = new Promise(function (resolve) { setTimeout(resolve, 2000); });
      const fonts = document.fonts && document.fonts.ready ? document.fonts.ready : null;
      const images = Promise.all(Array.from(document.images).map(function (img) {
        return img.complete ? null : new Promise(function (resolve) {
          img.addEventListener("load", resolve);
          img.addEventListener("error", resolve);
        });
      }));
      await Promise.race([Promise.all([fonts, images]), limit]);
      // Reading a layout property forces a synchronous layout. Animation frames
      // are not an option: WebKit never fires them in a window nobody can see.
      void scroller().scrollWidth;
      indexText();
      return api.pageCount();
    },

    pageCount() {
      return Math.max(1, Math.round(scroller().scrollWidth / pageWidth));
    },

    goTo(page) {
      scroller().scrollLeft = page * pageWidth;
      return scroller().scrollLeft;
    },

    totalLength() {
      return total;
    },

    pageForOffset: pageForOffset,

    // The first character on `page`: the smallest offset whose page is at least
    // `page`. Pages only grow with the offset, so a binary search finds it.
    offsetAtPage(page) {
      if (page <= 0 || total === 0) return 0;
      let lo = 0, hi = total;
      while (lo < hi) {
        const mid = (lo + hi) >> 1;
        if (pageForOffset(mid) >= page) hi = mid; else lo = mid + 1;
      }
      return Math.min(lo, total);
    },

    pageForFragment(id) {
      const element = document.getElementById(id);
      if (!element) return -1;
      return pageOfLeft(absoluteLeft(element.getBoundingClientRect()));
    },
  };

  window.__eink = api;
})();
