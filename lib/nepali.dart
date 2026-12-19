import 'package:flutter/services.dart';

/// English letters -> नेपाली (Roman phonetic typing), e.g. "raam" -> राम, "bindeshwaree" -> बिन्देश्वरी.
///
/// Typing guide: a = inherent vowel, aa = ा, i = ि, ii / ee = ी, u = ु, uu / oo = ू, e = े, ai = ै, o = ो, au = ौ.
/// Two letters: kh gh ch chh jh th dh ph bh sh ng gy (ज्ञ) tr (त्र) ksh / x (क्ष).
/// The first letter of every word is read as a small letter; a CAPITAL letter inside a word gives
/// T = ट, Th = ठ, D = ड, Dh = ढ, N = ण, S = ष, M = ं, H = ः. "~" = ँ, "|" = ।, digits become ०-९.
class Nepali {
  static const _cons = <String, String>{
    'chh': 'छ', 'ksh': 'क्ष',
    'kh': 'ख', 'gh': 'घ', 'ng': 'ङ', 'ch': 'च', 'jh': 'झ', 'gy': 'ज्ञ', 'tr': 'त्र',
    'Th': 'ठ', 'Dh': 'ढ', 'th': 'थ', 'dh': 'ध', 'ph': 'फ', 'bh': 'भ', 'sh': 'श', 'Sh': 'ष',
    'k': 'क', 'g': 'ग', 'c': 'च', 'j': 'ज', 'z': 'ज', 'x': 'क्ष', 'T': 'ट', 'D': 'ड', 'N': 'ण',
    't': 'त', 'd': 'द', 'n': 'न', 'p': 'प', 'f': 'फ', 'b': 'ब', 'm': 'म', 'y': 'य', 'r': 'र',
    'l': 'ल', 'w': 'व', 'v': 'व', 's': 'स', 'S': 'ष', 'h': 'ह', 'q': 'क',
  };

  // [independent vowel, vowel sign after a consonant]
  static const _vowels = <String, List<String>>{
    'aa': ['आ', 'ा'], 'ai': ['ऐ', 'ै'], 'au': ['औ', 'ौ'], 'ii': ['ई', 'ी'], 'ee': ['ई', 'ी'],
    'uu': ['ऊ', 'ू'], 'oo': ['ऊ', 'ू'],
    'a': ['अ', ''], 'i': ['इ', 'ि'], 'u': ['उ', 'ु'], 'e': ['ए', 'े'], 'o': ['ओ', 'ो'],
  };

  static String _norm(String r) {
    final b = StringBuffer();
    for (var i = 0; i < r.length; i++) {
      final c = r[i];
      b.write(i > 0 && 'TDNSMH'.contains(c) ? c : c.toLowerCase());
    }
    return b.toString();
  }

  /// Whole word -> Devanagari. A consonant at the end of the word is left bare ("ram" -> रम, "raam" -> राम).
  static String convert(String roman) {
    final r = _norm(roman);
    final out = StringBuffer();
    var pending = false; // last written thing is a consonant that still has no vowel sign
    var i = 0;
    while (i < r.length) {
      String? dev;
      var len = 0;
      for (final n in [3, 2, 1]) {
        if (i + n <= r.length && _cons.containsKey(r.substring(i, i + n))) {
          dev = _cons[r.substring(i, i + n)];
          len = n;
          break;
        }
      }
      if (dev != null) {
        if (pending) out.write('्'); // consonant + consonant -> conjunct
        out.write(dev);
        pending = true;
        i += len;
        continue;
      }
      List<String>? v;
      for (final n in [2, 1]) {
        if (i + n <= r.length && _vowels.containsKey(r.substring(i, i + n))) {
          v = _vowels[r.substring(i, i + n)];
          len = n;
          break;
        }
      }
      if (v != null) {
        out.write(pending ? v[1] : v[0]);
        pending = false;
        i += len;
        continue;
      }
      final c = r[i];
      out.write(c == 'M' ? 'ं' : c == 'H' ? 'ः' : c);
      pending = false;
      i++;
    }
    return out.toString();
  }
}

/// Put on a नेपाली text field: letters typed at the end of a word are converted as you type.
/// Pasting, deleting or typing Devanagari directly is left exactly as it is.
class NepaliTyping extends TextInputFormatter {
  String _roman = ''; // English letters of the word being typed
  int _start = 0; // where that word starts in the text
  String _shown = ''; // what it currently looks like in the text

  static const _digits = '०१२३४५६७८९';
  static final _letter = RegExp(r'[A-Za-z]');

  @override
  TextEditingValue formatEditUpdate(TextEditingValue old, TextEditingValue neu) {
    final sel = neu.selection;
    final pos = sel.baseOffset;
    final single = sel.isCollapsed &&
        pos > 0 &&
        old.selection.isCollapsed &&
        old.selection.baseOffset == pos - 1 &&
        neu.text.length == old.text.length + 1 &&
        neu.text.substring(0, pos - 1) == old.text.substring(0, pos - 1) &&
        neu.text.substring(pos) == old.text.substring(pos - 1);
    if (!single) {
      _roman = '';
      return neu;
    }
    final ch = neu.text[pos - 1];
    final before = old.text.substring(0, pos - 1);
    final after = old.text.substring(pos - 1);

    if (_letter.hasMatch(ch)) {
      final continuing = _roman.isNotEmpty && _start + _shown.length == pos - 1 && before.substring(_start) == _shown;
      if (!continuing) {
        _roman = '';
        _start = pos - 1;
      }
      _roman += ch;
      _shown = Nepali.convert(_roman);
      return TextEditingValue(
        text: before.substring(0, _start) + _shown + after,
        selection: TextSelection.collapsed(offset: _start + _shown.length),
      );
    }

    _roman = ''; // space, comma, digit... ends the word
    final d = '0123456789'.indexOf(ch);
    final rep = d >= 0 ? _digits[d] : (ch == '|' ? '।' : (ch == '~' ? 'ँ' : ch));
    if (rep == ch) return neu;
    return TextEditingValue(text: before + rep + after, selection: TextSelection.collapsed(offset: pos));
  }
}
