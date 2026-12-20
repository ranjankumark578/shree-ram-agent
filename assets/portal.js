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
  /* Describes every <input type=file>: id, name and the caption text around it (smallest container holding only it). */
  function fileInputs() {
    var all = Array.prototype.slice.call(document.querySelectorAll('input[type=file]'));
    return all.map(function (el, i) {
      var txt = '';
      for (var n = el.parentElement, d = 0; n && d < 5; n = n.parentElement, d++) {
        if (n.querySelectorAll('input[type=file]').length > 1) break;
        txt = n.textContent;
        if (norm(txt).length > 2) break;
      }
      var prev = el.previousElementSibling ? el.previousElementSibling.textContent : '';
      return {el: el, i: i, id: el.id || '', name: el.name || '',
              d: norm(el.id + ' ' + el.name + ' ' + prev + ' ' + txt).slice(0, 120)};
    });
  }
  var KEYS = {
    nomineeCitizenship: function (x) { return /nominee|हकवाला/.test(x) && /citizen|नागरिक/.test(x); },
    nominee: function (x) { return /nominee|हकवाला/.test(x) && !/citizen|नागरिक/.test(x); },
    signature: function (x) { return /sign|हस्ताक्षर/.test(x) && !/nominee|हकवाला/.test(x); },
    citizenship: function (x) { return /citizen|नागरिक|thumb|औंठा/.test(x) && !/nominee|हकवाला/.test(x); },
    photo: function (x) { return /photo|फोटो|picture|image|pic/.test(x) && !/sign|citizen|nominee|नागरिक|हकवाला/.test(x); }
  };
  function find(s, kind) {
    if (s.indexOf('file:') === 0) {
      var key = s.slice(5), list = fileInputs();
      if (/^\d+$/.test(key)) return list[+key] ? list[+key].el : null;
      for (var i = 0; i < list.length; i++) if (KEYS[key] && KEYS[key](list[i].d)) return list[i].el;
      return null;
    }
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

  // ---- dropdown matching: tolerant of case, spaces, word order and small spelling differences ----
  function nrm(t) { return (t || '').replace(/[\u00a0\s]+/g, ' ').trim().toLowerCase(); }
  function isPh(t) { return !t || /^<<.*>>$/.test(t) || t === 'select' || /^-+\s*select/.test(t); }
  function wordsOf(t) { return nrm(t).replace(/[^a-z0-9\u0900-\u097f ]+/g, ' ').split(' ').filter(Boolean); }
  function dice(a, b) {
    a = nrm(a); b = nrm(b);
    if (a === b) return 1;
    if (a.length < 2 || b.length < 2) return 0;
    var m = {}, n = 0, i;
    for (i = 0; i < a.length - 1; i++) { var g = a.substr(i, 2); m[g] = (m[g] || 0) + 1; }
    for (i = 0; i < b.length - 1; i++) { var h = b.substr(i, 2); if (m[h] > 0) { m[h]--; n++; } }
    return 2 * n / (a.length + b.length - 2);
  }
  function choices(el) {
    var r = [];
    for (var i = 0; i < el.options.length; i++) {
      var t = nrm(el.options[i].text);
      if (isPh(t)) continue;
      r.push({i: i, t: t, v: nrm(el.options[i].value)});
    }
    return r;
  }
  // Picks one option, or -1 when nothing fits OR when several fit equally (a wrong "Introduced By" is worse than a miss).
  function pick(el, v) {
    var lv = nrm(v);
    if (!lv) return -1;
    var L = choices(el), i, r;
    for (i = 0; i < L.length; i++) if (L[i].t === lv || L[i].v === lv) return L[i].i;
    var vw = wordsOf(v);
    function tier(test) {
      var n = 0, at = -1;
      for (var k = 0; k < L.length; k++) if (test(L[k])) { n++; at = L[k].i; }
      return n === 0 ? null : (n === 1 ? at : -1);
    }
    var tests = [
      function (c) { var w = wordsOf(c.t); return vw.length > 0 && vw.length <= w.length && w.slice(0, vw.length).join(' ') === vw.join(' '); },
      function (c) { var w = wordsOf(c.t); return vw.length > 0 && vw.every(function (x) { return w.indexOf(x) >= 0; }); },
      function (c) { return c.t.indexOf(lv) === 0; },
      function (c) { return c.t.indexOf(lv) >= 0; },
      function (c) { return c.t.length > 2 && lv.indexOf(c.t) >= 0; }
    ];
    for (i = 0; i < tests.length; i++) { r = tier(tests[i]); if (r !== null) return r; }
    var b1 = 0, b2 = 0; r = -1;
    for (i = 0; i < L.length; i++) {
      var d = dice(lv, L[i].t);
      if (d > b1) { b2 = b1; b1 = d; r = L[i].i; } else if (d > b2) b2 = d;
    }
    return (b1 >= 0.8 && b1 - b2 >= 0.05) ? r : -1;
  }
  function near(el, v) {
    var L = choices(el);
    if (!L.length) return ' [the portal list is empty - wait for it to load, then tap again]';
    var sc = L.map(function (c) { return {t: el.options[c.i].text.replace(/\s+/g, ' ').trim(), d: dice(v, c.t)}; })
      .sort(function (a, b) { return b.d - a.d; }).slice(0, 3);
    return ' [closest: ' + sc.map(function (x) { return x.t; }).join(' | ') + ']';
  }
  // Reads the real dropdown lists from the portal page: {fieldKey: [option text, ...]}.
  function options(map) {
    var out = {};
    Object.keys(map).forEach(function (k) {
      var el = find(map[k], 'any');
      if (!el || el.tagName !== 'SELECT') return;
      var arr = [];
      for (var i = 0; i < el.options.length; i++) {
        var t = el.options[i].text.replace(/[\u00a0\s]+/g, ' ').trim();
        if (isPh(nrm(t))) continue;
        arr.push(t);
      }
      if (arr.length) out[k] = arr;
    });
    return JSON.stringify(out);
  }

  // Fills inputs/selects/checkboxes and fires input+change (+jQuery) so ASP.NET validation sees them.
  function fill(F, C) {
    var miss = [], notes = [], ok = 0;
    function fire(el) {
      ['input', 'change', 'blur'].forEach(function (t) { el.dispatchEvent(new Event(t, {bubbles: true})); });
      if (window.jQuery) { try { jQuery(el).trigger('change'); } catch (e) {} }
    }
    Object.keys(F).forEach(function (s) {
      var el = find(s, 'any');
      if (!el) { miss.push(s); return; }
      var v = F[s];
      if (el.tagName === 'SELECT') {
        var idx = pick(el, v);
        if (idx < 0) { miss.push(s + ' = ' + v + near(el, v)); return; }
        var got = el.options[idx].text.replace(/\s+/g, ' ').trim();
        if (nrm(got) !== nrm(v)) notes.push(s.replace(/^label:/, '').split('|')[0] + ': "' + v + '" -> "' + got + '"');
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
    return 'Filled ' + ok + (miss.length ? '. Not found: ' + miss.join(', ') : '') + (notes.length ? '. Closest dropdown match used: ' + notes.join('; ') : '');
  }

  // Injects a base64 JPEG into <input type=file>; sels = selectors tried in order. Also queues it so a later
  // tap on the empty input attaches it. If nothing matches, lists the page's file inputs for diagnosis.
  function attach(sels, b64, name) {
    function put(el, n, d) {
      var bin = atob(d), u = new Uint8Array(bin.length);
      for (var i = 0; i < bin.length; i++) u[i] = bin.charCodeAt(i);
      var dt = new DataTransfer();
      dt.items.add(new File([u], n, {type: 'image/jpeg'}));
      el.files = dt.files;
      ['input', 'change'].forEach(function (t) { el.dispatchEvent(new Event(t, {bubbles: true})); });
      if (window.jQuery) { try { jQuery(el).trigger('change'); } catch (e) {} }
    }
    window.__srq = window.__srq || {};
    if (!window.__srl) {
      window.__srl = true;
      document.addEventListener('click', function (e) {
        var t = e.target;
        if (!t || t.type !== 'file' || t.files.length) return;
        for (var s in window.__srq) {
          if (find(s, 'file') === t) { e.preventDefault(); put(t, window.__srq[s].n, window.__srq[s].d); return; }
        }
      }, true);
    }
    for (var i = 0; i < sels.length; i++) {
      var el = find(sels[i], 'file');
      if (el) {
        window.__srq[sels[i]] = {n: name, d: b64};
        put(el, name, b64);
        return 'attached to ' + (el.id || el.name || 'input') + ' (' + el.files.length + ' file, ' + (el.files[0] ? el.files[0].size : 0) + ' bytes)';
      }
    }
    var l = fileInputs();
    return 'NOT FOUND. File inputs on this page: ' + (l.length ? l.map(function (x) { return '[' + x.i + '] id=' + x.id + ' name=' + x.name + ' text=' + x.d; }).join(' | ') : 'none (iframes: ' + document.querySelectorAll('iframe').length + ')');
  }

  return op === 'fill' ? fill(a[0], a[1]) : op === 'options' ? options(a[0]) : attach(a[0], a[1], a[2]);
}
