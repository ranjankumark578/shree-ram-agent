/// Offline name transliteration (English <-> नेपाली). Common name words are exact; others are a best guess.
const _words = {
  'ram': 'राम', 'shyam': 'श्याम', 'hari': 'हरि', 'krishna': 'कृष्ण', 'shiva': 'शिव', 'lal': 'लाल',
  'prasad': 'प्रसाद', 'bahadur': 'बहादुर', 'kumar': 'कुमार', 'nath': 'नाथ', 'dev': 'देव', 'narayan': 'नारायण',
  'yadav': 'यादव', 'sah': 'साह', 'shah': 'शाह', 'singh': 'सिंह', 'thakur': 'ठाकुर', 'mahato': 'महतो',
  'raut': 'राउत', 'patel': 'पटेल', 'gupta': 'गुप्ता', 'jha': 'झा', 'mandal': 'मण्डल', 'chaudhary': 'चौधरी',
  'paswan': 'पासवान', 'sharma': 'शर्मा', 'mahara': 'महरा', 'sahani': 'सहनी', 'kurmi': 'कुर्मी', 'miya': 'मियाँ',
  'ansari': 'अन्सारी', 'thapa': 'थापा', 'shrestha': 'श्रेष्ठ', 'tamang': 'तामाङ', 'lama': 'लामा',
};

const _cons = {
  'ksh': 'क्ष', 'chh': 'छ', 'gy': 'ज्ञ', 'kh': 'ख', 'gh': 'घ', 'ch': 'च', 'jh': 'झ', 'th': 'थ', 'dh': 'ध',
  'ph': 'फ', 'bh': 'भ', 'sh': 'श', 'k': 'क', 'g': 'ग', 'j': 'ज', 't': 'त', 'd': 'द', 'n': 'न', 'p': 'प',
  'f': 'फ', 'b': 'ब', 'm': 'म', 'y': 'य', 'r': 'र', 'l': 'ल', 'v': 'व', 'w': 'व', 's': 'स', 'h': 'ह',
  'c': 'क', 'q': 'क', 'z': 'ज', 'x': 'क्स',
};
// spelling: [independent vowel, matra]
const _vow = {
  'aa': ['आ', 'ा'], 'ai': ['ऐ', 'ै'], 'au': ['औ', 'ौ'], 'ee': ['ई', 'ी'], 'oo': ['ऊ', 'ू'],
  'a': ['अ', ''], 'i': ['इ', 'ि'], 'u': ['उ', 'ु'], 'e': ['ए', 'े'], 'o': ['ओ', 'ो'],
};

String _wordToNp(String w) {
  final known = _words[w];
  if (known != null) return known;
  var out = '', i = 0, afterCons = false;
  String? match(Map<String, Object> m) {
    for (var n = 3; n > 0; n--) {
      if (i + n <= w.length && m.containsKey(w.substring(i, i + n))) return w.substring(i, i + n);
    }
    return null;
  }

  while (i < w.length) {
    final v = match(_vow);
    if (v != null) {
      final end = i + v.length == w.length;
      out += !afterCons ? _vow[v]![0] : (v == 'a' && end ? 'ा' : (v == 'i' && end ? 'ी' : _vow[v]![1]));
      afterCons = false;
      i += v.length;
      continue;
    }
    final c = match(_cons);
    if (c == null) {
      out += w[i++];
      afterCons = false;
      continue;
    }
    out += (afterCons ? '्' : '') + _cons[c]!;
    afterCons = true;
    i += c.length;
  }
  return out;
}

const _npCons = {
  'क': 'k', 'ख': 'kh', 'ग': 'g', 'घ': 'gh', 'ङ': 'ng', 'च': 'ch', 'छ': 'chh', 'ज': 'j', 'झ': 'jh', 'ञ': 'n',
  'ट': 't', 'ठ': 'th', 'ड': 'd', 'ढ': 'dh', 'ण': 'n', 'त': 't', 'थ': 'th', 'द': 'd', 'ध': 'dh', 'न': 'n',
  'प': 'p', 'फ': 'ph', 'ब': 'b', 'भ': 'bh', 'म': 'm', 'य': 'y', 'र': 'r', 'ल': 'l', 'व': 'w', 'श': 'sh',
  'ष': 'sh', 'स': 's', 'ह': 'h',
};
const _npVow = {
  'अ': 'a', 'आ': 'a', 'इ': 'i', 'ई': 'i', 'उ': 'u', 'ऊ': 'u', 'ए': 'e', 'ऐ': 'ai', 'ओ': 'o', 'औ': 'au',
  'ा': 'a', 'ि': 'i', 'ी': 'i', 'ु': 'u', 'ू': 'u', 'ृ': 'ri', 'े': 'e', 'ै': 'ai', 'ो': 'o', 'ौ': 'au',
  'ं': 'n', 'ँ': 'n', 'ः': 'h',
};

String _wordToEn(String w) {
  var out = '';
  for (final e in _words.entries) {
    if (e.value == w) out = e.key;
  }
  if (out.isEmpty) {
    for (var i = 0; i < w.length; i++) {
      final c = _npCons[w[i]];
      if (c == null) {
        out += _npVow[w[i]] ?? (w[i] == '्' || w[i] == '़' ? '' : w[i]);
        continue;
      }
      out += c;
      final next = i + 1 < w.length ? w[i + 1] : '';
      final hasSign = next == '्' || (next != '' && 'ािीुूृेैोौ'.contains(next));
      final lastAfterConsonant = next == '' && i > 0 && w[i - 1] != '्';
      if (!hasSign && !lastAfterConsonant) out += 'a';
    }
  }
  return out.isEmpty ? out : out[0].toUpperCase() + out.substring(1);
}

String _each(String s, String Function(String) f) =>
    s.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).map(f).join(' ');

String toNepali(String s) => _each(s, (w) => _wordToNp(w.toLowerCase()));
String toEnglish(String s) => _each(s, _wordToEn);
