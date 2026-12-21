import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:file_picker/file_picker.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'member.dart';

/// One .zip holds members.json (every detail) and photos/ (every saved image).
class Backup {
  static final _db = DatabaseHelper.instance;

  /// Returns null if the user cancels the save dialog.
  static Future<String?> export([Member? only]) async {
    final members = only != null ? [only] : [...await _db.all(), ...await _db.trash()];
    if (members.isEmpty) return 'Nothing to back up';
    final zip = Archive();
    final list = <Map<String, Object>>[];
    var photos = 0, missing = 0;
    for (var i = 0; i < members.length; i++) {
      final m = members[i];
      final img = <String, String>{};
      for (final e in m.img.entries) {
        final file = File(e.value);
        if (!file.existsSync()) {
          missing++;
          continue;
        }
        final name = 'photos/${i}_${photos++}${p.extension(e.value)}';
        final bytes = await file.readAsBytes();
        zip.addFile(ArchiveFile(name, bytes.length, bytes));
        img[e.key] = name;
      }
      list.add({'status': m.status, 'f': m.f, 'img': img});
    }
    final json = utf8.encode(jsonEncode({'app': 'shree_ram_agent', 'version': 1, 'members': list}));
    zip.addFile(ArchiveFile('members.json', json.length, json));

    final d = DateTime.now();
    String t(int n) => n.toString().padLeft(2, '0');
    final saved = await FilePicker.platform.saveFile(
      fileName: 'shreeram_${only == null ? 'backup' : 'member_${only.name.replaceAll(RegExp(r'[^A-Za-z0-9]+'), '_')}'}_${d.year}${t(d.month)}${t(d.day)}_${t(d.hour)}${t(d.minute)}.zip',
      bytes: Uint8List.fromList(ZipEncoder().encode(zip)),
    );
    if (saved == null) return null;
    return 'Backed up ${members.length} member(s), $photos photo(s)'
        '${missing > 0 ? ' ($missing missing photo file(s) skipped)' : ''}';
  }

  static String _id(String status, Map<String, String> f) => jsonEncode([
        for (final k in ['firstName', 'middleName', 'lastName', 'mobile1', 'citizenshipNo', 'accountNo']) f[k] ?? ''
      ]);

  /// Lets the user choose a backup file. Returns null if cancelled.
  static Future<(Archive, List)?> _pick() async {
    final picked = await FilePicker.platform.pickFiles(type: FileType.any);
    final path = picked?.files.single.path;
    if (path == null) return null;
    final zip = ZipDecoder().decodeBytes(await File(path).readAsBytes());
    final manifest = zip.findFile('members.json');
    if (manifest == null) throw const FormatException('This is not a member backup file');
    final data = jsonDecode(utf8.decode(manifest.content as List<int>)) as Map<String, dynamic>;
    if (data['app'] != 'shree_ram_agent') throw const FormatException('This is not a member backup file');
    return (zip, data['members'] as List);
  }

  static Future<Map<String, String>> _photos(Archive zip, Map raw) async {
    final dir = Directory(p.join((await getApplicationDocumentsDirectory()).path, 'media'))..createSync(recursive: true);
    final img = <String, String>{};
    var n = 0;
    for (final e in Map<String, String>.from(raw['img'] as Map).entries) {
      final entry = zip.findFile(e.value);
      if (entry == null) continue;
      final out = File(p.join(dir.path, 'restore_${DateTime.now().microsecondsSinceEpoch}_${n++}${p.extension(e.value)}'));
      await out.writeAsBytes(entry.content as List<int>);
      img[e.key] = out.path;
    }
    return img;
  }

  /// One member from a single-member backup, to fill the New Member form (not saved yet).
  static Future<Member?> readOne() async {
    final b = await _pick();
    if (b == null) return null;
    final (zip, list) = b;
    if (list.length != 1) {
      throw const FormatException('This file has several members. Use Upload on the Members screen.');
    }
    final raw = list.first as Map;
    return Member(f: Map<String, String>.from(raw['f'] as Map), img: await _photos(zip, raw));
  }

  /// Adds members from a backup. Existing members are never overwritten.
  static Future<String?> import() async {
    final b = await _pick();
    if (b == null) return null;
    final (zip, list) = b;
    final have = {for (final m in [...await _db.all(), ...await _db.trash()]) _id(m.status, m.f)};
    var added = 0, skipped = 0;
    for (final raw in list) {
      final f = Map<String, String>.from(raw['f'] as Map);
      final status = raw['status'] as String;
      if (have.contains(_id(status, f))) {
        skipped++;
        continue;
      }
      await _db.save(Member(status: status, f: f, img: await _photos(zip, raw as Map)));
      added++;
    }
    return 'Restored $added member(s)${skipped > 0 ? ', skipped $skipped already on this phone' : ''}';
  }
}
