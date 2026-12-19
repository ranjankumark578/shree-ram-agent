import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

enum T { header, text, number, phone, date, select, check }

class F {
  final String tab, key, label;
  final T type;
  final List<String> opts;
  const F(this.tab, this.key, this.label, [this.type = T.text, this.opts = const []]);
}

class Member {
  static const pending = 'Pending Sync';
  static const synced = 'Synced';
  static const deleted = 'Deleted'; // recycle bin

  /// Mirrors the portal. Blank values are skipped on auto-fill (portal defaults stay).
  static const fields = <F>[
    F('basic', 'accountNo', 'Account No.'),
    F('basic', 'accountType', 'Account Type', T.select),
    F('basic', 'regDate', 'Reg. Date (B.S. yyyy/MM/dd)'),
    F('basic', 'memberType', 'Member Type', T.select),
    F('basic', 'panNo', 'PAN No.'),
    F('basic', 'firstName', 'First Name *'),
    F('basic', 'middleName', 'Middle Name'),
    F('basic', 'lastName', 'Last Name *'),
    F('basic', 'nameNp', 'सदस्यको नाम'),
    F('basic', 'caste', 'जाति', T.select),
    F('basic', 'shareType', 'Share Type', T.select),
    F('basic', 'gender', 'Gender', T.select, ['MALE', 'FEMALE', 'OTHER']),
    F('basic', 'dobBs', 'Date of Birth (B.S. yyyy/MM/dd)'),
    F('basic', 'dobAd', 'Date of Birth (A.D., for records only)', T.date),
    F('basic', 'occupation', 'Occupation', T.select),
    F('basic', 'citizenshipNo', 'Citizenship No.'),
    F('basic', 'issueDistrict', 'Issue District', T.select),
    F('basic', 'issueDate', 'Issue Date (B.S. yyyy/MM/dd)'),
    F('basic', 'nationality', 'Nationality', T.select),
    F('basic', 'nationalityId', 'Nationality ID'),
    F('basic', 'parentMemberNo', 'आमा बुवाको सदस्यता न.'),
    F('basic', '', 'Contact Details', T.header),
    F('basic', 'mobile1', 'Mobile No. 1', T.phone),
    F('basic', 'mobile2', 'Mobile No. 2', T.phone),
    F('basic', 'tel1', 'Telephone No. 1', T.phone),
    F('basic', 'tel2', 'Telephone No. 2', T.phone),
    F('basic', 'father', 'Father Name'),
    F('basic', 'fatherNp', 'बुवाको नाम'),
    F('basic', 'grandfather', 'Grand Father Name'),
    F('basic', 'grandfatherNp', 'बाजेको नाम'),
    F('address', '', 'Permanent Address', T.header),
    F('address', 'permMuni', 'VDC/Municipality'),
    F('address', 'permMuniNp', 'गा.पा./न.पा.'),
    F('address', 'permTole', 'Tole/Village'),
    F('address', 'permToleNp', 'टोलको नाम'),
    F('address', 'permWard', 'Ward No.', T.number),
    F('address', 'permWardNp', 'वडा न.'),
    F('address', 'permDistrict', 'District', T.select),
    F('address', 'permState', 'Permanent State', T.select),
    F('address', '', 'Web Address', T.header),
    F('address', 'email', 'Email'),
    F('address', 'website', 'Website'),
    F('address', '', 'Temporary Address', T.header),
    F('address', 'tempMuni', 'VDC/Municipality'),
    F('address', 'tempMuniNp', 'गा.पा./न.पा.'),
    F('address', 'tempTole', 'Tole/Village'),
    F('address', 'tempToleNp', 'टोलको नाम'),
    F('address', 'tempWard', 'Ward No.', T.number),
    F('address', 'tempWardNp', 'वडा न.'),
    F('address', 'tempDistrict', 'District', T.select),
    F('address', 'tempState', 'Temporary State', T.select),
    F('other', '', 'Family Details', T.header),
    F('other', 'mother', 'Mother Name'),
    F('other', 'motherNp', 'आमाको नाम'),
    F('other', 'spouse', 'Spouse Name'),
    F('other', 'spouseNp', 'Spouse Name (नेपाली)'),
    F('other', 'spouseOcc', 'Spouse Occupation', T.select),
    F('other', 'sons', 'Name Of Sons'),
    F('other', 'daughters', 'Daughters Names'),
    F('other', 'fatherInLaw', 'Father in Law'),
    F('other', 'fatherInLawNp', 'Father in Law (नेपाली)'),
    F('other', 'motherInLaw', 'Mother in Law'),
    F('other', 'motherInLawNp', 'Mother in Law (नेपाली)'),
    F('other', '', 'Nominee Details', T.header),
    F('other', 'nominee', 'Nominee Name'),
    F('other', 'nomineeNp', 'हकवालाको नाम'),
    F('other', 'nomineeCitNo', 'Nominee Citizenship No.'),
    F('other', 'nomineeIssueDistrict', 'Nominee Issue District', T.select),
    F('other', 'nomineeIssueDate', 'Nominee Issue Date (B.S. yyyy/MM/dd)'),
    F('other', 'nomineeDobBs', 'Nominee Date of Birth (B.S. yyyy/MM/dd)'),
    F('other', 'relation', 'Relation', T.select),
    F('other', 'introducedBy', 'Introduced By', T.select),
    F('other', '', 'Extra Details', T.header),
    F('other', 'education', 'Educational Status'),
    F('other', 'marital', 'Marital Status'),
    F('other', 'votingId', 'Voting Id'),
    F('other', 'otherInfo', 'Other Info'),
    F('other', 'otherInfo2', 'Other Info 2'),
    F('other', 'incomeSource', 'Income Source', T.select),
    F('other', 'purpose', 'सहकारीमा सदस्य बन्नुको उदेश्य'),
    F('other', 'otherCoop', 'आफै अर्को सहकारीको सदस्य भएमा'),
    F('other', '', 'Bottom bar (shown on every portal tab)', T.header),
    F('other', 'updateMiti', 'Update Miti (B.S. yyyy/MM/dd)'),
    F('other', 'annualTrans', 'Annual_Trans', T.number),
    F('other', 'kymUpdate', 'KYM Update', T.check),
    F('other', 'kymType', 'KYM Type', T.select),
    F('other', 'memberStatus', 'Status', T.select),
    F('group', 'groupName', 'Group Name / Code'),
    F('group', 'unit', 'Unit'),
    F('group', 'collector', 'Collector / Agent Name'),
    F('company', 'company', 'Company / Organization'),
    F('company', 'designation', 'Designation'),
    F('company', 'officeAddress', 'Office Address'),
  ];

  static final textKeys = [for (final f in fields) if (f.type != T.header) f.key];

  static const imageKeys = ['photo', 'signature', 'thumb', 'citizenship', 'nominee', 'nomineeCitizenship', 'extra'];
  /// Images that have a matching upload box on the portal ('thumb' and 'extra' are for the printed sheet only).
  static const portalImageKeys = ['photo', 'signature', 'nominee', 'citizenship', 'nomineeCitizenship'];

  /// File to upload to the portal for [k]. The portal's "Member Signature" box gets the drawn/photo signature first;
  /// the member's thumb-print photo is used only when there is no signature.
  String? portalImage(String k) {
    bool ok(String? p) => p != null && File(p).existsSync();
    if (k == 'signature') return ok(img['signature']) ? img['signature'] : (ok(img['thumb']) ? img['thumb'] : null);
    return img[k];
  }
  static const imageLabels = {
    'photo': 'Member Photo',
    'signature': 'Member Signature',
    'nominee': 'Nominee Photo',
    'citizenship': 'Member Citizenship',
    'nomineeCitizenship': 'Nominee Citizenship',
    'extra': 'Extra Photo (print only)',
    'thumb': 'Member Thumb Print (photo)',
  };

  static const defaults = {
    'permState': 'Madhesh',
    'permDistrict': 'Bara',
    'permMuni': 'Mahagadhimai',
    'annualTrans': '0',
    'memberStatus': 'NEW',
    'kymUpdate': 'false',
  };

  int? id;
  String status;
  final Map<String, String> f;
  final Map<String, String> img;

  Member({this.id, this.status = pending, Map<String, String>? f, Map<String, String>? img})
      : f = f ?? Map.of(defaults),
        img = img ?? {};

  String get name => [f['firstName'], f['middleName'], f['lastName']]
      .where((s) => s != null && s.isNotEmpty)
      .join(' ');
  String get phone => f['mobile1'] ?? '';

  Map<String, Object?> toRow() => {
        'id': id,
        'name': name,
        'phone': phone,
        'status': status,
        'data': jsonEncode({'f': f, 'img': img}),
      };

  factory Member.fromRow(Map<String, Object?> r) {
    final d = jsonDecode(r['data'] as String) as Map<String, dynamic>;
    return Member(
      id: r['id'] as int,
      status: r['status'] as String,
      f: Map<String, String>.from(d['f'] as Map),
      img: Map<String, String>.from(d['img'] as Map),
    );
  }
}

class DatabaseHelper {
  DatabaseHelper._();
  static final instance = DatabaseHelper._();

  Database? _db;

  Future<Database> get _database async => _db ??= await openDatabase(
        p.join(await getDatabasesPath(), 'members.db'),
        version: 1,
        onCreate: (d, _) => d.execute(
            'CREATE TABLE members(id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT, phone TEXT, status TEXT, data TEXT)'),
      );

  /// Active members (the recycle bin is not included).
  Future<List<Member>> all([String q = '']) async {
    final rows = await (await _database).query(
      'members',
      where: q.isEmpty ? 'status != ?' : 'status != ? AND (name LIKE ? OR phone LIKE ?)',
      whereArgs: q.isEmpty ? [Member.deleted] : [Member.deleted, '%$q%', '%$q%'],
      orderBy: 'id DESC',
    );
    return rows.map(Member.fromRow).toList();
  }

  /// Members in the recycle bin, newest deleted first.
  Future<List<Member>> trash() async {
    final rows = await (await _database).query('members', where: 'status = ?', whereArgs: [Member.deleted]);
    final l = rows.map(Member.fromRow).toList();
    l.sort((a, b) => (b.f['_deletedAt'] ?? '').compareTo(a.f['_deletedAt'] ?? ''));
    return l;
  }

  /// Items stay in the recycle bin this many days, then are erased for good.
  static const trashDays = 30;

  /// Erase recycle-bin members (and their photos) that were deleted 30 or more days ago.
  Future<void> purgeOldTrash() async {
    final now = DateTime.now();
    for (final m in await trash()) {
      final d = DateTime.tryParse(m.f['_deletedAt'] ?? '');
      if (d != null && now.difference(d).inDays >= trashDays) await delete(m);
    }
  }

  /// Move to the recycle bin (nothing is erased now; photos stay).
  Future<void> moveToTrash(Member m) async {
    m.f['_prevStatus'] = m.status;
    m.f['_deletedAt'] = DateTime.now().toIso8601String();
    m.status = Member.deleted;
    await save(m);
  }

  Future<void> restore(Member m) async {
    m.status = m.f.remove('_prevStatus') ?? Member.pending;
    m.f.remove('_deletedAt');
    await save(m);
  }

  Future<void> save(Member m) async {
    final d = await _database;
    final row = m.toRow();
    if (m.id == null) {
      row.remove('id');
      m.id = await d.insert('members', row);
    } else {
      await d.update('members', row, where: 'id = ?', whereArgs: [m.id]);
    }
  }

  Future<void> setStatus(int id, String status) async => (await _database)
      .update('members', {'status': status}, where: 'id = ?', whereArgs: [id]);

  /// Permanent delete (members + photos). Only used from the recycle bin.
  Future<void> delete(Member m) async {
    for (final path in m.img.values) {
      final f = File(path);
      if (f.existsSync()) f.deleteSync();
    }
    await (await _database).delete('members', where: 'id = ?', whereArgs: [m.id]);
  }
}
