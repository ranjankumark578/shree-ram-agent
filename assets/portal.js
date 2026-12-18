function (op, a) {
  var CTRL = {
    any: 'input:not([type=hidden]):not([type=file]):not([type=checkbox]):not([type=radio]):not([type=button]):not([type=submit]):not([disabled]),select:not([disabled]),textarea:not([disabled])',
    file: 'input[type=file]',
    check: 'input[type=checkbox]'
  };
  function norm(t) { return (t || '').replace(/\s+/g, ' ').replace(/[*:]/g, '').trim().toLowerCase(); }
  function lookup(root, text, kind, nth, after) {
    var want = norm(text), ex = [], sw = [];
    var caps = root.querySelectorAll('label,span,td,th,b,strong,p,div,legend');
    for (var i = 0; i < caps.length; i++) {
      var c = caps[i];
      if (c.tagName !== 'LABEL' && c.children.length) continue;
      if (after && !(after.compareDocumentPosition(c) & 4)) continue;
      var t = norm(c.textContent);
      if (t === want) ex.push(c);
      else if (t.indexOf(want) === 0 && t.length < want.length + 40) sw.push(c);
    }
    var c0 = (ex.length ? ex : sw)[nth || 0];
    if (!c0) return null;
    if (c0.htmlFor) { var byId = document.getElementById(c0.htmlFor); if (byId) return byId; }
    for (var n = c0, d = 0; n && d < 4; n = n.parentElement, d++) {
      var cs = n.querySelectorAll(CTRL[kind]);
      for (var j = 0; j < cs.length; j++) {
        if (c0.compareDocumentPosition(cs[j]) & 4) return cs[j];
      }
    }
    return null;
  }
  function scopeOf(sec) {
    var hs = document.querySelectorAll('legend,h1,h2,h3,h4,h5,h6,span,b,strong,p,div,label');
    for (var i = 0; i < hs.length; i++) {
      if (hs[i].children.length === 0 && norm(hs[i].textContent) === norm(sec)) return hs[i];
    }
    return null;
  }
  function find(s, kind) {
    if (s.indexOf('label:') !== 0) return document.querySelector(s);
    var parts = s.slice(6).split('|'), sec = null, nth = 0;
    parts.slice(1).forEach(function (q) {
      if (q.indexOf('in:') === 0) sec = q.slice(3);
      else if (q.indexOf('n:') === 0) nth = parseInt(q.slice(2), 10);
    });
    if (!sec) return lookup(document, parts[0], kind, nth, null);
    var h = scopeOf(sec);
    if (!h) return null;
    for (var n = h.parentElement; n; n = n.parentElement) {
      var r = lookup(n, parts[0], kind, nth, h);
      if (r) return r;
    }
    return null;
  }

  // Fills inputs/selects/checkboxes and fires input+change (+jQuery) so ASP.NET validation sees them.
  function fill(F, C) {
    var miss = [], ok = 0;
    function fire(el) {
      ['input', 'change', 'blur'].forEach(function (t) { el.dispatchEvent(new Event(t, {bubbles: true})); });
      if (window.jQuery) { try { jQuery(el).trigger('change'); } catch (e) {} }
    }
    Object.keys(F).forEach(function (s) {
      var el = find(s, 'any');
      if (!el) { miss.push(s); return; }
      var v = F[s];
      if (el.tagName === 'SELECT') {
        var lv = v.toLowerCase(), idx = -1, part = -1;
        for (var i = 0; i < el.options.length; i++) {
          var o = el.options[i], ot = o.text.trim().toLowerCase(), ov = o.value.toLowerCase();
          if (ov === lv || ot === lv) { idx = i; break; }
          if (part < 0 && lv && (ot.indexOf(lv) >= 0 || (ot && lv.indexOf(ot) >= 0))) part = i;
        }
        if (idx < 0) idx = part;
        if (idx < 0) { miss.push(s + ' = ' + v); return; }
        el.selectedIndex = idx;
      } else { el.value = v; }
      fire(el); ok++;
    });
    Object.keys(C).forEach(function (s) {
      var el = find(s, 'check');
      if (!el) { miss.push(s); return; }
      if (el.checked !== C[s]) el.click();
      ok++;
    });
    return 'Filled ' + ok + (miss.length ? '. Not found: ' + miss.join(', ') : '');
  }

  // Injects a base64 JPEG into <input type=file>; also queues it so a later tap on the empty input attaches it.
  function attach(sel, b64, name) {
    function put(el, n, d) {
      var bin = atob(d), u = new Uint8Array(bin.length);
      for (var i = 0; i < bin.length; i++) u[i] = bin.charCodeAt(i);
      var dt = new DataTransfer();
      dt.items.add(new File([u], n, {type: 'image/jpeg'}));
      el.files = dt.files;
      ['input', 'change'].forEach(function (t) { el.dispatchEvent(new Event(t, {bubbles: true})); });
    }
    window.__srq = window.__srq || {};
    window.__srq[sel] = {n: name, d: b64};
    if (!window.__srl) {
      window.__srl = true;
      document.addEventListener('click', function (e) {
        var t = e.target;
        if (!t || t.type !== 'file') return;
        for (var s in window.__srq) {
          if (find(s, 'file') === t && !t.files.length) { e.preventDefault(); put(t, window.__srq[s].n, window.__srq[s].d); return; }
        }
      }, true);
    }
    var el = find(sel, 'file');
    if (!el) return 'input not found';
    put(el, name, b64);
    return 'attached';
  }

  return op === 'fill' ? fill(a[0], a[1]) : attach(a[0], a[1], a[2]);
}
