import 'package:flutter/material.dart';

import 'member.dart';

/// Deleted members wait here: restore them, delete them forever one by one, or empty the whole bin.
class RecycleBinScreen extends StatefulWidget {
  const RecycleBinScreen({super.key});

  @override
  State<RecycleBinScreen> createState() => _RecycleBinScreenState();
}

class _RecycleBinScreenState extends State<RecycleBinScreen> {
  final _db = DatabaseHelper.instance;
  List<Member> _items = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    await _db.purgeOldTrash();
    final r = await _db.trash();
    if (mounted) setState(() => _items = r);
  }

  String _when(Member m) {
    final d = DateTime.tryParse(m.f['_deletedAt'] ?? '');
    if (d == null) return '';
    String t(int n) => n.toString().padLeft(2, '0');
    final left = DatabaseHelper.trashDays - DateTime.now().difference(d).inDays;
    final when = left <= 1 ? 'erased automatically within a day' : 'erased automatically in $left days';
    return 'Deleted ${d.year}-${t(d.month)}-${t(d.day)} ${t(d.hour)}:${t(d.minute)} - $when';
  }

  Future<bool> _confirm(String title, String body, String yes) async =>
      await showDialog<bool>(
        context: context,
        builder: (_) => AlertDialog(
          title: Text(title),
          content: Text(body),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(yes)),
          ],
        ),
      ) ??
      false;

  Future<void> _forever(Member m) async {
    if (!await _confirm('Delete forever?', '${m.name} and their photos will be erased from this phone. This cannot be undone.', 'Delete forever')) return;
    await _db.delete(m);
    _load();
  }

  Future<void> _empty() async {
    if (_items.isEmpty) return;
    if (!await _confirm('Empty recycle bin?', 'All ${_items.length} member(s) and their photos will be erased from this phone. This cannot be undone.', 'Empty bin')) return;
    for (final m in _items) {
      await _db.delete(m);
    }
    _load();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Recycle bin'), actions: [
        IconButton(tooltip: 'Empty recycle bin', icon: const Icon(Icons.delete_forever), onPressed: _items.isEmpty ? null : _empty),
      ]),
      body: _items.isEmpty
          ? const Center(child: Text('Recycle bin is empty'))
          : ListView.builder(
              padding: const EdgeInsets.only(bottom: 24),
              itemCount: _items.length + 1,
              itemBuilder: (_, i) {
                if (i == 0) {
                  return const Padding(
                    padding: EdgeInsets.fromLTRB(16, 12, 16, 4),
                    child: Text('Items are erased automatically 30 days after they were deleted.',
                        style: TextStyle(fontSize: 12, color: Colors.black54)),
                  );
                }
                final m = _items[i - 1];
                return Card(
                  margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  child: Column(children: [
                    ListTile(
                      title: Text(m.name.isEmpty ? '(no name)' : m.name),
                      subtitle: Text('${m.phone}  ${m.f['citizenshipNo'] ?? ''}\n${_when(m)}'.trim()),
                      isThreeLine: true,
                    ),
                    Wrap(alignment: WrapAlignment.end, children: [
                      TextButton.icon(
                          onPressed: () async {
                            await _db.restore(m);
                            _load();
                          },
                          icon: const Icon(Icons.restore),
                          label: const Text('Restore')),
                      TextButton.icon(
                          onPressed: () => _forever(m),
                          icon: const Icon(Icons.delete_forever, color: Colors.red),
                          label: const Text('Delete forever', style: TextStyle(color: Colors.red))),
                      const SizedBox(width: 8),
                    ]),
                  ]),
                );
              },
            ),
    );
  }
}
