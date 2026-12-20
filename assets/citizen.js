/* Offline citizenship reader: parser ported unchanged from the tamsuk app. Called as (fn)(op, [photos]) where each
   photo is a list of OCR words {t: text, c: confidence 0-1, v: [[x,y]x4]}. Returns JSON {f: {appField: value}, unsure: [keys]}. */
function (op, args) {
  var MIN_CONF = 50;
const DOTS = v => /^[.\s]*$/.test(v);
const np = s => s.replace(/[0-9]/g, d => '०१२३४५६७८९'[d]);
const en = s => s.replace(/[०-९]/g, d => '०१२३४५६७८९'.indexOf(d));
const DISTRICTS = {
 'कोशी': 'ताप्लेजुङ:Taplejung पाँचथर:Panchthar इलाम:Ilam झापा:Jhapa मोरङ:Morang सुनसरी:Sunsari धनकुटा:Dhankuta तेह्रथुम:Terhathum संखुवासभा:Sankhuwasabha भोजपुर:Bhojpur सोलुखुम्बु:Solukhumbu ओखलढुंगा:Okhaldhunga खोटाङ:Khotang उदयपुर:Udayapur',
 'मधेश': 'सप्तरी:Saptari सिराहा:Siraha धनुषा:Dhanusha महोत्तरी:Mahottari सर्लाही:Sarlahi रौतहट:Rautahat बारा:Bara पर्सा:Parsa',
 'बागमती': 'सिन्धुली:Sindhuli रामेछाप:Ramechhap दोलखा:Dolakha सिन्धुपाल्चोक:Sindhupalchok काभ्रेपलाञ्चोक:Kavrepalanchok ललितपुर:Lalitpur भक्तपुर:Bhaktapur काठमाडौं:Kathmandu नुवाकोट:Nuwakot रसुवा:Rasuwa धादिङ:Dhading मकवानपुर:Makwanpur चितवन:Chitwan',
 'गण्डकी': 'गोरखा:Gorkha लमजुङ:Lamjung तनहुँ:Tanahun स्याङ्जा:Syangja कास्की:Kaski मनाङ:Manang मुस्ताङ:Mustang म्याग्दी:Myagdi पर्वत:Parbat बागलुङ:Baglung नवलपुर:Nawalpur',
 'लुम्बिनी': 'गुल्मी:Gulmi पाल्पा:Palpa रुपन्देही:Rupandehi कपिलवस्तु:Kapilvastu अर्घाखाँची:Arghakhanchi प्यूठान:Pyuthan रोल्पा:Rolpa दाङ:Dang बाँके:Banke बर्दिया:Bardiya परासी:Parasi',
 'कर्णाली': 'डोल्पा:Dolpa मुगु:Mugu हुम्ला:Humla जुम्ला:Jumla कालिकोट:Kalikot दैलेख:Dailekh जाजरकोट:Jajarkot सल्यान:Salyan सुर्खेत:Surkhet',
 'सुदूरपश्चिम': 'बाजुरा:Bajura बझाङ:Bajhang अछाम:Achham डोटी:Doti कैलाली:Kailali कञ्चनपुर:Kanchanpur डडेल्धुरा:Dadeldhura बैतडी:Baitadi दार्चुला:Darchula'
};
/* common reading slips: व/ब, भ/म, long/short vowels, nasal marks */
const plain = s => (s || '').replace(/[ंँ़]/g, '').replace(/व/g, 'ब').replace(/भ/g, 'म').replace(/ी/g, 'ि').replace(/ू/g, 'ु').replace(/ो$/, 'ा');
function distance(a, b) {
    let row = [...Array(b.length + 1).keys()];
    for (let i = 1; i <= a.length; i++) {
        const next = [i];
        for (let j = 1; j <= b.length; j++) next[j] = Math.min(next[j - 1] + 1, row[j] + 1, row[j - 1] + (a[i - 1] !== b[j - 1]));
        row = next;
    }
    return row[b.length];
}
const DLIST = Object.entries(DISTRICTS).flatMap(([province, list]) => list.split(' ').map(x => { const [name, english] = x.split(':'); return { name, english, province }; }));
function findDistrict(v) {
    if (/^(जिल्ला|जिल्‍ला|District)$/i.test(v || '')) return null;   // the label itself is close to जुम्ला
    if (!v) return null;
    if (/^[A-Za-z]/.test(v)) return DLIST.find(d => d.english.toLowerCase() === v.toLowerCase()) || null;
    /* split districts: the province cannot be known without East/West */
    if (/^(नवलपरासी|रुकुम)/.test(v)) return { name: v, province: '' };
    const k = plain(v), exact = DLIST.find(d => plain(d.name) === k);
    if (exact) return exact;
    return null;
}

function completeDetails(read) {
    const p = { ...read }, doubt = {};
    /* unsure readings fill the field too (orange) when nothing surer was read */
    [['name', 0], ['bsYear', 1], ['father', 2], ['district', 4], ['municipality', 5], ['ward', 6], ['num', 8], ['issueDist', 9], ['issueDate', 10]].forEach(([k, i]) => {
        if (!p[k] && p['w_' + k]) { p[k] = p['w_' + k]; doubt[i] = 1; if (i === 4) doubt[3] = doubt[7] = 1; if (i === 5 || i === 6) doubt[7] = 1; }
    });
    const rawDistrict = p.district;
    /* district: permanent address first, English side confirms it, birth place only as a last resort */
    const nep = findDistrict(p.district), eng = findDistrict(p.enDistrict);
    delete p.district; delete p.province;
    const d = eng || nep;
    if (d) {
        p.district = d.name;
        if (d.province) p.province = d.province;
        if (eng && nep && eng.name !== nep.name) doubt[3] = doubt[4] = doubt[7] = 1;
    } else if (rawDistrict && /^[\u0900-\u097F ]{3,}$/.test(rawDistrict)) { p.district = rawDistrict; doubt[4] = doubt[7] = 1; }
    if (p.enNum) {
        const clean = p.enNum.replace(/\s/g, '');
        if (p.num && en(p.num) !== clean) doubt[8] = 1;   // the two sides disagree
        p.num = clean;
    }
    /* व and ब look alike to the reader: the English spelling settles it */
    if (p.municipality && /^B/i.test(p.enMunicipality || '') && p.municipality[0] === 'व') p.municipality = 'ब' + p.municipality.slice(1);
    const iss = findDistrict(p.issueDist);
    if (iss) p.issueDist = iss.name;
    else if (p.issueDist && /^[\u0900-\u097F ]{3,}$/.test(p.issueDist) && !/प्रशासन|कार्या/.test(p.issueDist)) doubt[9] = 1;
    else if (p.district) { p.issueDist = p.district; doubt[9] = 1; }   // last resort: same district, orange to check
    else delete p.issueDist;

    const wards = [p.ward, p.enWard].filter(Boolean).map(w => +en(w));
    if (wards.length) {
        if (wards.some(w => w !== wards[0])) doubt[6] = doubt[7] = 1;
        p.ward = String(wards[0]);
    }

    if (p.municipality) p.municipality = p.municipality.split(' ').filter((w, i) => !i || !DLIST.some(x => plain(x.name) === plain(w))).join(' ');

    /* another copy on the card spells it differently, or a word is visibly broken: leave it empty */
    const copies = [p.bMunicipality, p.fMunicipality].filter(Boolean);
    if (p.municipality && copies.some(m => m !== p.municipality && distance(plain(m), plain(p.municipality)) <= 3)) doubt[5] = doubt[7] = 1;
    if (/(^| )[\u093E-\u094D]/.test(p.father || '')) doubt[2] = 1;
    if (/(^| )[\u093E-\u094D]/.test(p.name || '')) doubt[0] = 1;
    p.doubt = doubt;
    return p;
}

/* rebuild printed rows from word positions, also for sideways photos */
function toRows(annotation) {
    const words = [];
    (annotation?.pages || []).forEach(pg => pg.blocks.forEach(b => b.paragraphs.forEach(p => p.words.forEach(w => {
        const v = w.boundingBox.vertices.map(q => ({ x: q.x || 0, y: q.y || 0 }));
        words.push({ v, text: w.symbols.map(s => s.text).join(''), confidence: (w.confidence ?? 0) * 100 });
    }))));
    if (!words.length) return [];
    let sx = 0, sy = 0;
    words.forEach(w => { sx += w.v[1].x - w.v[0].x; sy += w.v[1].y - w.v[0].y; });
    const a = -Math.atan2(sy, sx), cos = Math.cos(a), sin = Math.sin(a);
    words.forEach(w => {
        const r = w.v.map(q => ({ x: q.x * cos - q.y * sin, y: q.x * sin + q.y * cos }));
        w.x = Math.min(...r.map(q => q.x));
        w.y = r.reduce((s, q) => s + q.y, 0) / 4;
        w.h = Math.max(...r.map(q => q.y)) - Math.min(...r.map(q => q.y));
    });
    const rows = [];
    words.sort((p, q) => p.y - q.y).forEach(w => {
        const row = rows[rows.length - 1];
        if (row && Math.abs(w.y - row.y) < w.h * 0.6) { row.words.push(w); row.y += (w.y - row.y) / row.words.length; }
        else rows.push({ y: w.y, words: [w] });
    });
    rows.forEach(r => r.words.sort((p, q) => p.x - q.x));
    return rows;
}

function parseCitizenship(lines) {
    const out = {};
    const rows = lines.map(l => {
        let text = '', conf = [];
        l.words.forEach(w => {
            /* Vision splits punctuation into separate words, so join it back */
            const join = /^[.,:;\/\-।()]/.test(w.text) || /[.\/\-(]$/.test(text);
            if (text && !join) { text += ' '; conf.push(100); }
            text += w.text;
            for (let i = 0; i < w.text.length; i++) conf.push(/[\u0900-\u097F0-9]/.test(w.text[i]) ? w.confidence : 100);
        });
        const keep = [...text].map(c => !/[\u200b-\u200d\ufeff]/.test(c));
        conf = conf.filter((_, i) => keep[i] ?? true);
        text = [...text].filter((_, i) => keep[i]).join('').replace(/[\u2010-\u2015\u2212]/g, '-');
        return { text, conf };
    });
    function grab(key, re, list = rows) {
        if (out[key]) return;
        for (const r of list) {
            const m = re.exec(r.text);
            if (!m || !m[1]) continue;
            const at = m.index + m[0].indexOf(m[1]);
            if (Math.min(...r.conf.slice(at, at + m[1].length)) >= MIN_CONF) { out[key] = m[1].trim(); return; }
            if (!out['w_' + key]) out['w_' + key] = m[1].trim();   // unsure reading: kept, later shown orange instead of left empty
        }
    }
    const D = '[0-9०-९]', W = '[\\u0900-\\u0963\\u0971-\\u097F]+', S = '[\\s:ः\\-–.,]*';
    const re = s => new RegExp(s);
    const NAME = '(' + W + '(?: ' + W + '){0,3}?)(?=\\s*(?:लिङ|ठेगाना|नागरिकता|ना\\.|जन्म|स्थायी|[^\\u0900-\\u097F\\s]|$))';
    const DATE = '(' + D + '{4}\\s*[/\\-.।]\\s*' + D + '{1,3}\\s*[/\\-.।]\\s*' + D + '{1,3})';
    const start = rows.findIndex(r => /स्था.?ी\s*(?:बास|वास|ठेगाना)|(?:बास|वास)\s*स्थान/.test(r.text));
    const perm = start < 0 ? [] : rows.slice(start, start + 3).filter(r => !/जन्म\s*मिति/.test(r.text));

    /* citizenship no. = the arrowed line at the very top of the front, above नाम थर; never the father's / mother's number */
    const nameAt = rows.findIndex(r => /^\s*नाम/.test(r.text) && !/अधिकारी|दर्जा/.test(r.text));
    const ownRow = r => !/आमा|पति|बाबु|बुबा|ठेगाना/.test(r.text);
    const topRows = (nameAt > 0 ? rows.slice(0, nameAt) : rows).filter(ownRow);
    grab('num', /[नर]ा?\.?\s*प्र\.?\s*(?:प\.?\s*)?नं[\s:ः.\-]*([0-9०-९]{2}\s*-\s*[0-9०-९]{1,2}\s*-\s*[0-9०-९]{2,3}\s*-\s*[0-9०-९]{4,6})/, topRows);
    grab('name', re('नाम\\s*,?\\s*थर' + S + NAME), rows.filter(r => /^\s*नाम/.test(r.text) && !/अधिकारी|दर्जा/.test(r.text)));
    grab('father', re('(?:[बव]ा[बव][ुू]?|बुबा)(?:को)?\\s*नाम\\s*,?\\s*थर' + S + NAME));
    grab('spouse', re('पत्नीको\\s*नाम\\s*,?\\s*थर' + S + NAME));
    grab('province', re('प्रदेश' + S + '(' + W + ')'), perm);
    grab('district', re('जिल्ला' + S + '(' + W + ')'), perm);
    grab('municipality', /(?:[नम]\s*[.\-]?\s*पा|गा\s*[.\-]?\s*पा|वि\s*\.?\s*स|पालिका)[\s.:ः\-\/]*(?:उ\.?म\.?न\.?पा[\s.:]*)?([\u0900-\u0963\u0971-\u097F]+(?: (?!वड)[\u0900-\u0963\u0971-\u097F]+)?)/, perm);
    grab('ward', re('वडा\\s*नं' + S + '(' + D + '{1,2})'), perm);
    /* the address is printed several times on the card: read every copy so they can be compared */
    const MUN = /(?:[नम]\s*[.\-]?\s*पा|गा\s*[.\-]?\s*(?:पा|वि\s*\.?\s*स)|पालिका)[\s.:ः\-\/]*([\u0900-\u0963\u0971-\u097F]{3,})/;
    const WARD = /(?:वड.?ा\s*नं|पा\s*\.?\s*-)[\s.:ः\-–]*([0-9०-९]{1,2})(?![0-9०-९])/;
    const bAt = rows.findIndex(r => /ज.{1,3}\s*स्थान/.test(r.text));
    const birth = bAt < 0 ? [] : rows.slice(bAt, start > bAt ? start : bAt + 2);
    grab('bDistrict', re('जिल्ला' + S + '(' + W + ')'), birth);
    grab('bMunicipality', MUN, birth);
    grab('bWard', WARD, birth);
    const fAt = rows.findIndex(r => /[बव]ा[बव][ुू]?.{0,3}\s*नाम|बुबा/.test(r.text));
    const fadr = fAt < 0 ? [] : rows.slice(fAt + 1, fAt + 3).filter(r => !/आमा|पति/.test(r.text));
    grab('fMunicipality', /([\u0900-\u0963\u0971-\u097F]{4,})[\s.]*(?:[नम]\s*\.?\s*पा|गा\s*\.?\s*पा)/, fadr);
    grab('fWard', WARD, fadr);
    /* English side: the last match belongs to the permanent address */
    const back = [...rows].reverse();
    grab('enDistrict', /District\s*[:.]?\s*([A-Za-z]{3,}(?: (?:East|West))?)/i, back);
    grab('enWard', /Ward\s*No\s*[.:]*\s*([0-9]{1,2})(?![0-9])/i, back);
    /* older cards: number like 331044/22903; the English side prints it most cleanly */
    grab('enNum', /Certificate\s*No\.?\s*[:.,\-]*\s*([0-9]{2,6}(?:\s?[-\/]\s?[0-9]{1,6}){1,3})/i);
    grab('num', /[नर]?ा?\.?\s*प्र\.?\s*नं[\s:ः.,\-]*([0-9०-९]{2,6}(?:[-\/][0-9०-९]{1,6}){1,3})/, topRows);
    grab('enMunicipality', /(?:VDC|V\.D\.C\.?|Municipality)\s*[:.]?\s*([A-Za-z]{3,})/i, back);
    grab('issueDist', re('जिल्ला\\s*प्रशासन\\s*कार्या\\S*?[\\s:ः\\-–.,]+(' + W + ')'));
    if (!out.issueDist) {
        const ai = rows.findIndex(r => /प्रशासन\s*कार्या|कार्यालय/.test(r.text) && !/फेला|पार्नु|बुझा|कार्यालयमा/.test(r.text));
        if (ai >= 0) for (const r of rows.slice(ai + 1, ai + 3)) {
            const t = r.text.replace(/[.\s…]+$/, '').trim();
            if (/^[\u0900-\u0963\u0971-\u097F]{2,}(?: [\u0900-\u0963\u0971-\u097F]+)?$/.test(t) && !/नेपाली|प्रमाण|नागरिक/.test(t)) { out.issueDist = t; break; }
        }
    }
    if (!out.father && !out.w_father) {
        const bi = rows.findIndex(r => /जन्म\s*मिति|साल/.test(r.text)), c = bi >= 0 ? rows[bi + 1] : null;
        const m = c && !/आमा|पति|ठेगाना/.test(c.text) && /थर[\s:ः.\-]*((?:(?!ना[.\s]*प्र)[\u0900-\u0963\u0971-\u097F]+ ?){1,4})/.exec(c.text);
        if (m) out.w_father = m[1].trim();
    }
    grab('sex', /लि[ङड]?्?ग[\s:ः.\-]*(महिला|पुरुष|अन्य)/);
    grab('sex', /Sex[\s:.\-]*(Female|Male|Other)/i);
    grab('issueDate', re('जारी\\s*(?:गरेको\\s*)?(?:मिति)?[\\s:ः;.,\\-]*' + DATE));
    if (!rows.some(r => r.text.includes('प्रतिलिपि'))) grab('issueDate', re('^\\s*मिति' + S + DATE));
    grab('bsYear', re('साल' + S + '([२2][०0]' + D + '{2})'));
    grab('bsMonth', re('महिना' + S + '(' + D + '{1,2})'));
    grab('bsDay', re('[गश]ते' + S + '(' + D + '{1,2})'));
    if (!out.bsMonth && out.bsYear) grab('bsMonth', re('महिना' + S + '(' + D + '{1,2})'));
    /* back of the card prints the English date of birth too: use it when the Nepali one fails */
    grab('adYear', /Y\s*e\s*a\s*r\s*[:.\s]*((?:19|20)[0-9]{2})/i);
    grab('adMonth', /Month\s*[:.]?\s*\S{0,2}?\s*(JAN|FEB|MAR|APR|MAY|JUN|JUL|AUG|SEP|OCT|NOV|DEC)/i);
    if (out.issueDate) {
        const m = re('^(' + D + '{4})\\s*([/\\-.।])\\s*(' + D + '{1,3})\\s*[/\\-.।]\\s*(' + D + '{1,3})$').exec(out.issueDate);
        if (!m) out.issueDate_u = '1';
        else {
            const trim = x => { while (x.length > 2 && /^[0०]/.test(x)) x = x.slice(1); return x; };
            const mo = trim(m[3]), dy = trim(m[4]), y = +en(m[1]);
            const bad = mo.length > 2 || dy.length > 2 || +en(mo) < 1 || +en(mo) > 12 || +en(dy) < 1 || +en(dy) > 32 || y < 2000 || y > 2085;
            if (mo !== m[3] || dy !== m[4] || bad) out.issueDate_u = '1';
            if (!bad || mo !== m[3] || dy !== m[4]) out.issueDate = m[1] + m[2] + mo.padStart(2, '०') + m[2] + dy.padStart(2, '०');
        }
    }
    if (out.name) out.name = out.name.split(/ (?=\S*ड्ग|महिला|पुरुष)/)[0];
    return out;
}


  var photos = args[0], latin = args[1] || [], out = {}, lines = [], enRows = [];
  function annOf(words) {
    return {pages: [{blocks: [{paragraphs: [{words: words.map(function (w) {
      return {confidence: w.c, symbols: Array.from(w.t).map(function (ch) { return {text: ch}; }),
              boundingBox: {vertices: w.v.map(function (q) { return {x: q[0], y: q[1]}; })}};
    })}]}]}]};
  }
  function textOf(rows) { return rows.map(function (r) { return r.words.map(function (w) { return w.text; }).join(' '); }); }
  photos.forEach(function (words, i) {
    var rows = toRows(annOf(words));
    lines.push('--- photo ' + (i + 1) + ' (Nepali) ---'); textOf(rows).forEach(function (t) { lines.push(t); });
    Object.entries(parseCitizenship(rows)).forEach(function (kv) { if (!out[kv[0]]) out[kv[0]] = kv[1]; });
  });
  /* English (Latin) reading: only the English-side details are taken from it */
  var EN_KEYS = ['enDistrict', 'enWard', 'enNum', 'enMunicipality', 'sex', 'adYear', 'adMonth'];
  latin.forEach(function (words, i) {
    var rows = toRows(annOf(words)), t = textOf(rows);
    lines.push('--- photo ' + (i + 1) + ' (English) ---'); t.forEach(function (x) { lines.push(x); });
    var got = parseCitizenship(rows);
    EN_KEYS.forEach(function (k) { if (!out[k] && got[k]) out[k] = got[k]; });
    t.forEach(function (x) { enRows.push(x); });
  });
  /* English name: "Full Name: SURENDRA RONIYAR" on the back (or Name on the front) */
  var enName = '';
  enRows.some(function (x) {
    if (/father|mother|spouse|husband|wife|office|district|municipal|certificate|issue|birth|permanent/i.test(x)) return false;
    var m = /(?:Full\s*)?Name\s*[:.\-]*\s*([A-Za-z]{2,}(?: [A-Za-z]{2,}){0,3})/i.exec(x);
    if (m) { enName = m[1].trim().split(/\s+/).map(function (w) { return w[0].toUpperCase() + w.slice(1).toLowerCase(); }).join(' '); return true; }
    return false;
  });
  var p = completeDetails(out), d = p.doubt || {}, f = {}, unsure = [];
  var cut = function (n) { return (n || '').replace(/\s*(?:लि[\u0900-\u097F]*|पुरुष|महिला|अन्य|Sex|Male|Female)(?:\s.*)?$/i, '').trim(); };
  p.name = cut(p.name); p.father = cut(p.father); p.spouse = cut(p.spouse);
  var PROV = {'कोशी': 'Koshi', 'मधेश': 'Madhesh', 'बागमती': 'Bagmati', 'गण्डकी': 'Gandaki', 'लुम्बिनी': 'Lumbini', 'कर्णाली': 'Karnali', 'सुदूरपश्चिम': 'Sudurpashchim'};
  var dg = function (s) { return String(en(String(s))); };
  var pad = function (s) { s = dg(s); return s.length < 2 ? '0' + s : s; };
  function put(k, v, flag) { if (!v) return; f[k] = v; if (flag) unsure.push(k); }
  put('nameNp', p.name, d[0]);
  if (enName && enName.split(' ').length >= 2 && enName.split(' ').every(function (w) { return w.length >= 3; })) { var tk = enName.split(' '); put('firstName', tk[0]); if (tk.length > 1) put('lastName', tk[tk.length - 1]); var npN = (p.name || '').split(/\s+/).filter(Boolean).length; if (tk.length > 2 && (!npN || tk.length <= npN)) put('middleName', tk.slice(1, -1).join(' ')); else if (tk.length > 2) { put('firstName', tk[0], true); put('lastName', tk[tk.length - 1], true); } }
  put('fatherNp', p.father, d[2]);
  put('spouseNp', p.spouse);
  var dist = findDistrict(p.district);
  put('permDistrict', dist && dist.english ? dist.english : '', d[4]);
  put('permState', PROV[p.province] || '', d[3]);
  put('permMuniNp', p.municipality, d[5]);
  put('permMuni', p.enMunicipality, d[5]);
  if (p.ward) { put('permWard', dg(p.ward), d[6]); put('permWardNp', np(dg(p.ward)), d[6]); }
  put('citizenshipNo', p.num ? dg(p.num) : '', d[8]);
  var iss = findDistrict(p.issueDist);
  put('issueDistrict', iss && iss.english ? iss.english : '', d[9]);
  put('issueDate', p.issueDate ? dg(p.issueDate).replace(/[-.।]/g, '/') : '', d[10] || p.issueDate_u);
  /* Date of birth: English side of the back (AD) + Nepali side of the front (BS), cross-checked */
  var blob = lines.join('\n'), notes = [];
  var ay = /Y\s*e\s*a\s*r\s*[:.\s]*((?:19|20)\d{2})/i.exec(blob), am = /Month\s*[:.]?\s*(\d{1,2})\b/i.exec(blob), adm = /Day\s*[:.]?\s*(\d{1,2})\b/i.exec(blob);
  var MON = ['JAN', 'FEB', 'MAR', 'APR', 'MAY', 'JUN', 'JUL', 'AUG', 'SEP', 'OCT', 'NOV', 'DEC'];
  var aY = ay ? +ay[1] : 0, aM = am ? +am[1] : (p.adMonth ? MON.indexOf(String(p.adMonth).slice(0, 3).toUpperCase()) + 1 : 0), aD = adm ? +adm[1] : 0;
  if (aY && aM >= 1 && aM <= 12 && aD >= 1 && aD <= 31) put('dobAd', aY + '-' + pad(aM) + '-' + pad(aD));
  var expY = aY && aM ? aY + ((aM > 4 || (aM === 4 && aD >= 14)) ? 57 : 56) : 0;
  var bY = p.bsYear ? +dg(p.bsYear) : 0, bM = p.bsMonth ? +dg(p.bsMonth) : 0, bD = p.bsDay ? +dg(p.bsDay) : 0;
  if (!(bY && bM && bD)) {   /* loose fallback: the digits on the "साल / महिना / गते" line, in order */
    var bl = lines.filter(function (l) { return /जन्म\s*मिति|साल|सल|महि|[गश]त/.test(l) && /[0-9०-९]/.test(l); })[0];
    if (bl) {
      var nums = (dg(bl).match(/\d+/g) || []), yi = -1;
      nums.forEach(function (x, i) { if (yi < 0 && x.length === 4 && /^20/.test(x)) yi = i; });
      if (yi >= 0) { bY = bY || +nums[yi]; bM = bM || +nums[yi + 1] || 0; bD = bD || +nums[yi + 2] || 0; }
      else if (nums.length >= 2 && !bM) { bM = +nums[nums.length - 2]; bD = +nums[nums.length - 1]; }
    }
  }
  var bUnsure = !!p.dob_u;
  if (expY && (!bY || Math.abs(bY - expY) > 1)) { bY = expY; bUnsure = true; }
  if (bY && bM >= 1 && bM <= 12 && bD >= 1 && bD <= 32) put('dobBs', bY + '/' + pad(bM) + '/' + pad(bD), bUnsure);
  else notes.push('Date of birth (B.S.) not readable' + (aY ? ' - A.D. date of birth filled; use Check / zoom to read the B.S. date' : ' - use Check / zoom'));
  var mm = /आमाको\s*नाम\s*,?\s*थर[\s:ः.\-]*((?:(?!ना[.\s]*प्र)[\u0900-\u0963\u0971-\u097F]+ ?){1,4})/.exec(blob);
  if (mm) put('motherNp', mm[1].trim());
  /* Gender: Nepali "लिङ्ग: पुरुष/महिला" (front) and English "Sex: Male/Female" (back), cross-checked */
  function sexNp(t) { return /महि?ि?ला|महीला/.test(t) ? 'FEMALE' : /पुर[ुू]ष/.test(t) ? 'MALE' : /अन्य/.test(t) ? 'OTHER' : ''; }
  function sexEn(t) { return /female/i.test(t) ? 'FEMALE' : /\bmale\b/i.test(t) ? 'MALE' : /\bother\b/i.test(t) ? 'OTHER' : ''; }
  var mNp = /लि[ङड]?[्]?ग[\s:ः.\-]*(\S+)/.exec(blob), mEn = /S\s*e\s*x[\s:.\-]*([A-Za-z]+)/i.exec(blob);
  var gNp = sexNp(mNp ? mNp[1] : '') || sexNp(p.sex || p.w_sex || ''), gEn = sexEn(mEn ? mEn[1] : '') || sexEn(p.sex || '');
  var gLoose = '';
  if (!gNp && !gEn) { gLoose = sexNp(blob) || sexEn(blob); }
  var g = gEn || gNp || gLoose;
  if (g) put('gender', g, (gEn && gNp && gEn !== gNp) || (!gEn && !gNp));
  else notes.push('Gender not readable - choose it manually');
  return JSON.stringify({f: f, unsure: unsure, lines: lines, notes: notes});
}
