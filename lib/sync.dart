import 'dart:convert';
import 'dart:io';

import 'package:android_intent_plus/android_intent.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:path/path.dart' as p;
import 'package:url_launcher/url_launcher.dart';

import 'chrome_sync.dart';
import 'mapping.dart';
import 'member.dart';
import 'portal_opts.dart';

/// Opens a link in Chrome (falls back to the default browser).
Future<void> openInChrome({String url = PortalFieldMapping.portalUrl}) async {
  try {
    await AndroidIntent(action: 'action_view', data: url, package: 'com.android.chrome').launch();
  } catch (_) {
    await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
  }
}

/// Runs assets/portal.js: op = 'fill' | 'attach' | 'options'.
Future<String> _js(InAppWebViewController? c, String op, List args) async {
  final js = await rootBundle.loadString('assets/portal.js');
  final r = await c?.evaluateJavascript(source: '($js)(${jsonEncode(op)}, ${jsonEncode(args)})');
  return '${r ?? 'No result'}';
}

class WebviewSyncScreen extends StatefulWidget {
  final Member member;
  const WebviewSyncScreen({super.key, required this.member});

  @override
  State<WebviewSyncScreen> createState() => _WebviewSyncScreenState();
}

class _WebviewSyncScreenState extends State<WebviewSyncScreen> {
  InAppWebViewController? _wc;
  double _progress = 0;
  bool _desktop = false;

  void _snack(String s) => ScaffoldMessenger.of(context)
      .showSnackBar(SnackBar(content: Text(s), duration: const Duration(seconds: 8)));

  /// Reads the portal's real dropdown lists (Introduced By ...) and keeps them for the form's pickers.
  Future<void> _grab() async {
    try {
      await PortalOpts.mergeJson(await _js(_wc, 'options', [PortalOpts.selectors()]));
    } catch (_) {}
  }

  Future<void> _autoFill() async {
    await _grab();
    final fields = <String, String>{};
    PortalFieldMapping.textFields.forEach((k, sel) {
      final v = widget.member.f[k] ?? '';
      if (!PortalFieldMapping.isPlaceholder(sel) && v.isNotEmpty) fields[sel] = v;
    });
    final checks = <String, bool>{};
    PortalFieldMapping.checkboxes.forEach((k, sel) {
      if (!PortalFieldMapping.isPlaceholder(sel)) checks[sel] = widget.member.f[k] == 'true';
    });
    final r = await _js(_wc, 'fill', [fields, checks]);
    _snack('$r\nTip: if dependent dropdowns (state/district) reload, tap again.');
  }

  Future<void> _attach() async {
    final out = <String>[];
    for (final k in Member.portalImageKeys) {
      final path = widget.member.portalImage(k);
      if (path == null || !File(path).existsSync()) {
        out.add('${Member.imageLabels[k]}: no photo saved');
        continue;
      }
      final b64 = base64Encode(await File(path).readAsBytes());
      final usedThumb = k == 'signature' && path == widget.member.img['thumb'];
      out.add('${Member.imageLabels[k]}${usedThumb ? ' (thumb print used)' : ''}: ${await _js(_wc, 'attach', [PortalFieldMapping.fileInputs[k], b64, p.basename(path)])}');
    }
    if (!mounted) return;
    showDialog<void>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Photo upload'),
        content: SingleChildScrollView(child: SelectableText(out.join('\n\n'))),
        actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('OK'))],
      ),
    );
  }

  Future<void> _markSynced() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Mark as Synced?'),
        content: const Text('Only confirm after you tapped Save on the portal and it succeeded.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Not yet')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Yes, synced')),
        ],
      ),
    );
    if (ok == true) {
      await DatabaseHelper.instance.setStatus(widget.member.id!, Member.synced);
      if (mounted) Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.member.name), actions: [
        IconButton(
            tooltip: _desktop ? 'Mobile view' : 'Desktop view',
            onPressed: () async {
              setState(() => _desktop = !_desktop);
              await _wc?.setSettings(
                  settings: InAppWebViewSettings(
                      preferredContentMode: _desktop ? UserPreferredContentMode.DESKTOP : UserPreferredContentMode.MOBILE));
              await _wc?.reload();
            },
            icon: Icon(_desktop ? Icons.smartphone : Icons.desktop_windows)),
        IconButton(
            tooltip: 'Open in Chrome (with Auto-Fill)',
            onPressed: () => ChromeSync.open(widget.member),
            icon: const Icon(Icons.open_in_browser)),
        IconButton(onPressed: () => _wc?.reload(), icon: const Icon(Icons.refresh)),
      ]),
      body: Column(children: [
        if (_progress < 1) LinearProgressIndicator(value: _progress),
        Expanded(
          child: InAppWebView(
            initialUrlRequest: URLRequest(url: WebUri(PortalFieldMapping.portalUrl)),
            initialSettings: InAppWebViewSettings(
              javaScriptEnabled: true,
              domStorageEnabled: true,
              supportZoom: true,
              mixedContentMode: MixedContentMode.MIXED_CONTENT_ALWAYS_ALLOW,
            ),
            onWebViewCreated: (c) => _wc = c,
            onProgressChanged: (_, v) => setState(() => _progress = v / 100),
            onLoadStop: (_, __) => Future.delayed(const Duration(milliseconds: 1500), _grab),
          ),
        ),
      ]),
      bottomNavigationBar: SafeArea(
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.all(8),
          child: Row(children: [
            FilledButton.icon(
                onPressed: _autoFill,
                icon: const Icon(Icons.edit_note),
                label: const Text('Auto-Fill Text & Dropdowns')),
            const SizedBox(width: 8),
            FilledButton.tonalIcon(
                onPressed: _attach,
                icon: const Icon(Icons.attach_file),
                label: const Text('Attach All Photos')),
            const SizedBox(width: 8),
            FilledButton.tonalIcon(
                onPressed: _markSynced,
                icon: const Icon(Icons.check_circle),
                label: const Text('Mark as Synced')),
          ]),
        ),
      ),
    );
  }
}
