import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import 'backup.dart';
import 'chrome_sync.dart';
import 'doc.dart';
import 'form.dart';
import 'member.dart';
import 'sync.dart';
import 'trash.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (kDebugMode) {
    await InAppWebViewController.setWebContentsDebuggingEnabled(true);
  }
  runApp(const AgentApp());
}

class AgentApp extends StatelessWidget {
  const AgentApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'Shree Ram Agent',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(useMaterial3: true, colorSchemeSeed: Colors.teal),
        home: const MemberListScreen(),
      );
}

class MemberListScreen extends StatefulWidget {
  const MemberListScreen({super.key});

  @override
  State<MemberListScreen> createState() => _MemberListScreenState();
}

class _MemberListScreenState extends State<MemberListScreen> {
  final _db = DatabaseHelper.instance;
  List<Member> _items = [];
  String _q = '';

  @override
  void initState() {
    super.initState();
    _db.purgeOldTrash().whenComplete(_load); // recycle-bin items older than 30 days are erased
  }

  Future<void> _load() async {
    final r = await _db.all(_q.trim());
    if (mounted) setState(() => _items = r);
  }

  bool _busy = false;

  Future<void> _backup(Future<String?> Function() job) async {
    setState(() => _busy = true);
    String? msg;
    try {
      msg = await job();
    } catch (e) {
      msg = 'Failed: $e';
    }
    if (!mounted) return;
    setState(() => _busy = false);
    await _load();
    if (msg != null && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
    }
  }

  Future<void> _open(Widget page) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => page));
    _load();
  }

  Future<void> _delete(Member m) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Move to recycle bin?'),
        content: Text('${m.name} will be moved to the recycle bin. You can restore it from there within 30 days.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Move')),
        ],
      ),
    );
    if (ok == true) {
      await _db.moveToTrash(m);
      _load();
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(
          content: const Text('Moved to recycle bin'),
          action: SnackBarAction(
              label: 'Undo',
              onPressed: () async {
                await _db.restore(m);
                _load();
              }),
        ));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Members'), bottom: _busy ? const PreferredSize(preferredSize: Size.fromHeight(4), child: LinearProgressIndicator()) : null, actions: [
        IconButton(
            tooltip: 'Backup all details and photos',
            icon: const Icon(Icons.backup),
            onPressed: _busy ? null : () => _backup(Backup.export)),
        IconButton(
            tooltip: 'Upload backup (restore)',
            icon: const Icon(Icons.upload_file),
            onPressed: _busy ? null : () => _backup(Backup.import)),
        IconButton(
            tooltip: 'Recycle bin',
            icon: const Icon(Icons.delete_outline),
            onPressed: () => _open(const RecycleBinScreen())),
      ]),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: TextField(
            decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                hintText: 'Search name or phone',
                border: OutlineInputBorder()),
            onChanged: (v) {
              _q = v;
              _load();
            },
          ),
        ),
        Expanded(
          child: _items.isEmpty
              ? const Center(child: Text('No members yet'))
              : ListView.builder(
                  padding: const EdgeInsets.only(bottom: 88),
                  itemCount: _items.length,
                  itemBuilder: (_, i) => _card(_items[i]),
                ),
        ),
      ]),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _open(const MemberFormScreen()),
        icon: const Icon(Icons.add),
        label: const Text('New Member'),
      ),
    );
  }

  Widget _card(Member m) {
    final done = m.status == Member.synced;
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: Column(children: [
        ListTile(
          title: Text(m.name.isEmpty ? '(no name)' : m.name),
          subtitle: Text('${m.phone}  ${m.f['citizenshipNo'] ?? ''}'.trim()),
          trailing: Chip(
            label: Text(m.status),
            backgroundColor: done ? Colors.green.shade100 : Colors.orange.shade100,
          ),
        ),
        Wrap(alignment: WrapAlignment.end, crossAxisAlignment: WrapCrossAlignment.center, children: [
          TextButton.icon(
              onPressed: () => _open(MemberFormScreen(member: m)),
              icon: const Icon(Icons.edit),
              label: const Text('Edit')),
          TextButton.icon(
              onPressed: () => _delete(m),
              icon: const Icon(Icons.delete),
              label: const Text('Bin')),
          IconButton(
              tooltip: 'Backup this member',
              onPressed: _busy ? null : () => _backup(() => Backup.export(m)),
              icon: const Icon(Icons.backup)),
          IconButton(
              tooltip: 'Download / print member sheet',
              onPressed: () => _open(MemberDocScreen(member: m)),
              icon: const Icon(Icons.picture_as_pdf)),
          IconButton(
              tooltip: 'Sync inside the app instead of Chrome',
              onPressed: () => _open(WebviewSyncScreen(member: m)),
              icon: const Icon(Icons.phone_android)),
          FilledButton.tonalIcon(
              onPressed: () async {
                try {
                  await ChromeSync.open(m);
                } catch (e) {
                  if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not start Chrome sync: $e')));
                }
              },
              icon: const Icon(Icons.sync),
              label: const Text('Sync to Portal')),
          const SizedBox(width: 8),
        ]),
        const SizedBox(height: 6),
      ]),
    );
  }
}
