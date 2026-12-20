import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_foreground_task/flutter_foreground_task.dart';

import 'mapping.dart';
import 'member.dart';
import 'portal_opts.dart';
import 'sync.dart';

/// "Sync in Chrome": a tiny proxy inside the app. Chrome opens http://127.0.0.1:<port>/..., the app fetches the
/// real portal page, adds an Auto-Fill / Attach Photos / Mark Synced bar to it and passes everything else
/// (login, cookies, saves, uploads) straight through. Keep the app open (in recents) while using Chrome.
class ChromeSync {
  static const _host = 'dainikinv.luniva.info.np';
  static HttpServer? _server;
  static final _client = HttpClient()
    ..findProxy = ((_) => 'DIRECT')
    ..connectionTimeout = const Duration(seconds: 20);
  static Member? _m;

  static String get _local => 'http://127.0.0.1:${_server!.port}';

  static bool _fgInit = false;

  /// Foreground service + notification so Android does not freeze the app (and the proxy) while Chrome is on screen.
  static Future<void> _keepAlive() async {
    try {
      if (!_fgInit) {
        FlutterForegroundTask.init(
          androidNotificationOptions: AndroidNotificationOptions(
            channelId: 'portal_sync',
            channelName: 'Portal sync',
            channelDescription: 'Keeps Chrome sync running',
            channelImportance: NotificationChannelImportance.LOW,
            priority: NotificationPriority.LOW,
          ),
          iosNotificationOptions: const IOSNotificationOptions(),
          foregroundTaskOptions: ForegroundTaskOptions(
            eventAction: ForegroundTaskEventAction.nothing(),
            allowWakeLock: true,
            allowWifiLock: true,
          ),
        );
        _fgInit = true;
      }
      await FlutterForegroundTask.requestNotificationPermission();
      if (!await FlutterForegroundTask.isRunningService) {
        await FlutterForegroundTask.startService(
          serviceId: 8765,
          notificationTitle: 'Shree Ram Agent',
          notificationText: 'Portal sync is running in Chrome',
        );
      }
    } catch (_) {}
  }

  static Future<void> _stopKeepAlive() async {
    try {
      await FlutterForegroundTask.stopService();
    } catch (_) {}
  }

  static Future<void> open(Member m) async {
    _m = m;
    await _keepAlive();
    if (_server == null) {
      try {
        _server = await HttpServer.bind(InternetAddress.loopbackIPv4, 8765);
      } catch (_) {
        _server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      }
      _server!.autoCompress = false; // we set exact content-length ourselves
      _server!.listen(_handle);
    }
    await openInChrome(url: '$_local${Uri.parse(PortalFieldMapping.portalUrl).path}');
  }

  static Future<void> _handle(HttpRequest req) async {
    try {
      if (req.uri.path.startsWith('/__agent/')) {
        await _agent(req);
      } else {
        await _proxy(req);
      }
    } catch (e) {
      try {
        req.response
          ..statusCode = 502
          ..headers.contentType = ContentType.text
          ..write('Shree Ram Agent proxy error: $e\nIs the phone online and the app still open?');
        await req.response.close();
      } catch (_) {}
    }
  }

  // ---------------- agent endpoints ----------------
  static Future<void> _agent(HttpRequest req) async {
    final r = req.response;
    final path = req.uri.path;
    final m = _m;
    if (m == null) {
      r.statusCode = 404;
    } else if (path == '/__agent/' || path == '/__agent') {
      r.headers.contentType = ContentType.html;
      r.write('<meta name="viewport" content="width=device-width,initial-scale=1"><body style="font:18px sans-serif;padding:24px">'
          '<h2>Shree Ram Agent proxy is running &#10003;</h2><p>Member: ${m.name}</p>'
          '<p><a href="${Uri.parse(PortalFieldMapping.portalUrl).path}">Open portal Member Entry</a></p></body>');
    } else if (path == '/__agent/agent.js') {
      r.headers.contentType = ContentType('application', 'javascript', charset: 'utf-8');
      r.headers.set('cache-control', 'no-store');
      r.write(await _agentJs(m));
    } else if (path.startsWith('/__agent/img/')) {
      final f = m.portalImage(path.split('/').last);
      if (f != null && File(f).existsSync()) {
        r.headers.contentType = ContentType('image', 'jpeg');
        r.add(await File(f).readAsBytes());
      } else {
        r.statusCode = 404;
      }
    } else if (path == '/__agent/options' && req.method == 'POST') {
      // the real dropdown lists read from the portal page (Introduced By, Relation ...)
      final n = await PortalOpts.mergeJson(await utf8.decoder.bind(req).join());
      r.write('ok $n');
    } else if (path == '/__agent/synced') {
      await DatabaseHelper.instance.setStatus(m.id!, Member.synced);
      r.write('ok');
      _stopKeepAlive();
    } else {
      r.statusCode = 404;
    }
    await r.close();
  }

  static Future<String> _agentJs(Member m) async {
    final portal = await rootBundle.loadString('assets/portal.js');
    final fields = <String, String>{};
    PortalFieldMapping.textFields.forEach((k, sel) {
      final v = m.f[k] ?? '';
      if (!PortalFieldMapping.isPlaceholder(sel) && v.isNotEmpty) fields[sel] = v;
    });
    final checks = <String, bool>{};
    PortalFieldMapping.checkboxes.forEach((k, sel) {
      if (!PortalFieldMapping.isPlaceholder(sel)) checks[sel] = m.f[k] == 'true';
    });
    final files = <String, List<String>>{};
    for (final k in Member.portalImageKeys) {
      final f = m.portalImage(k);
      if (f != null && File(f).existsSync()) files[k] = PortalFieldMapping.fileInputs[k]!;
    }
    return '''(function () {
  if (window.__sragent) return; window.__sragent = 1;
  var SR = $portal;
  var FIELDS = ${jsonEncode(fields)}, CHECKS = ${jsonEncode(checks)}, FILES = ${jsonEncode(files)};
  var SELS = ${jsonEncode(PortalOpts.selectors())};
  function grab() { try { var j = SR('options', [SELS]); if (j && j !== '{}') fetch('/__agent/options', {method: 'POST', body: j}); } catch (e) {} }
  setTimeout(grab, 1500); setTimeout(grab, 6000);
  // Go straight to Member Entry: after login the portal lands on the dashboard, so jump once to the form.
  var TARGET = '${Uri.parse(PortalFieldMapping.portalUrl).path}', P = location.pathname.toLowerCase();
  if (document.querySelector('input[type=password]')) { sessionStorage.removeItem('sr_jumped'); }
  else if (P !== TARGET.toLowerCase() && (P === '/' || P.indexOf('/home') === 0 || P.indexOf('/dashboard') === 0) && !sessionStorage.getItem('sr_jumped')) {
    sessionStorage.setItem('sr_jumped', '1'); location.replace(TARGET); return;
  }
  var bar = document.createElement('div');
  var DESK = localStorage.getItem('sr_desk') !== '0';
  function layout() {
    var vp = document.querySelector('meta[name=viewport]');
    if (!vp) { vp = document.createElement('meta'); vp.name = 'viewport'; document.head.appendChild(vp); }
    vp.content = DESK ? 'width=1100' : 'width=device-width, initial-scale=1';
    var k = DESK ? Math.max(1, 1100 / Math.min(screen.width, 480)) : 1;
    bar.style.zoom = k; bar.style.width = (100 / k) + '%';
  }
  bar.style.cssText = 'position:fixed;left:0;bottom:0;z-index:2147483647;background:#00695c;padding:6px;display:flex;gap:6px;flex-wrap:wrap;font:14px sans-serif;box-sizing:border-box';
  function btn(t, fn) {
    var b = document.createElement('button'); b.type = 'button'; b.textContent = t;
    b.style.cssText = 'flex:1;min-width:22%;padding:10px 4px;border:0;border-radius:6px;background:#fff;color:#004d40;font-weight:bold';
    b.onclick = fn; bar.appendChild(b); return b;
  }
  btn('Auto-Fill', function () { grab(); alert(SR('fill', [FIELDS, CHECKS]) + '\\nTip: if state/district dropdowns reload, tap again.'); });
  btn('Attach Photos', async function () {
    var out = [];
    for (var k in FILES) {
      try {
        var buf = new Uint8Array(await (await fetch('/__agent/img/' + k)).arrayBuffer()), s = '';
        for (var i = 0; i < buf.length; i += 8192) s += String.fromCharCode.apply(null, buf.subarray(i, i + 8192));
        out.push(k + ': ' + SR('attach', [FILES[k], btoa(s), k + '.jpg']));
      } catch (e) { out.push(k + ': failed ' + e); }
    }
    alert(out.length ? out.join('\\n\\n') : 'No photos saved for this member');
  });
  btn('Mark Synced', function () {
    if (confirm('Only after the portal Save succeeded. Mark this member as Synced?'))
      fetch('/__agent/synced', {method: 'POST'}).then(function () { alert('Marked as Synced'); });
  });
  var db = btn(DESK ? 'Mobile view' : 'Desktop view', function () {
    DESK = !DESK; localStorage.setItem('sr_desk', DESK ? '1' : '0'); db.textContent = DESK ? 'Mobile view' : 'Desktop view'; layout();
  });
  document.body.appendChild(bar);
  document.body.style.paddingBottom = '90px';
  layout();
})();''';
  }

  // ---------------- reverse proxy to the portal ----------------
  static const _skipReq = {'host', 'connection', 'accept-encoding', 'content-length', 'transfer-encoding', 'upgrade', 'if-none-match', 'if-modified-since'};
  static const _skipRes = {'transfer-encoding', 'content-length', 'connection', 'content-encoding', 'keep-alive', 'etag', 'last-modified'};

  static Future<void> _proxy(HttpRequest req) async {
    final local = _local;
    final c = await _client.openUrl(req.method, Uri.parse('http://$_host${req.uri}'));
    c.followRedirects = false;
    req.headers.forEach((n, vs) {
      if (_skipReq.contains(n)) return;
      for (final v in vs) {
        c.headers.add(n, v.replaceAll(local, 'http://$_host'));
      }
    });
    c.headers.set('accept-encoding', 'identity');
    if (req.method != 'GET' && req.method != 'HEAD') {
      if (req.contentLength >= 0) c.contentLength = req.contentLength;
      await c.addStream(req);
    }
    final r = await c.close().timeout(const Duration(seconds: 40));
    final res = req.response..statusCode = r.statusCode;
    final mime = (r.headers.contentType?.mimeType ?? '').toLowerCase();
    final textual = mime.contains('html') || mime.contains('javascript') || mime.contains('json') || mime.contains('css');
    r.headers.forEach((n, vs) {
      if (_skipRes.contains(n)) return;
      for (var v in vs) {
        if (n == 'location') v = v.replaceAll('http://$_host', local).replaceAll('https://$_host', local);
        if (n == 'set-cookie') {
          v = v.replaceAll(RegExp(r';\s*domain=[^;]*', caseSensitive: false), '').replaceAll(RegExp(r';\s*secure', caseSensitive: false), '');
        }
        res.headers.add(n, v);
      }
    });
    if (textual) {
      final b = await r.fold<BytesBuilder>(BytesBuilder(), (b, d) => b..add(d));
      var s = utf8.decode(b.takeBytes(), allowMalformed: true);
      s = s
          .replaceAll('http://$_host', local)
          .replaceAll('https://$_host', local)
          .replaceAll('//$_host', '//127.0.0.1:${_server!.port}');
      if (mime.contains('html')) {
        const tag = '<script src="/__agent/agent.js"></script>';
        final i = s.toLowerCase().lastIndexOf('</body>');
        s = i >= 0 ? s.substring(0, i) + tag + s.substring(i) : s + tag;
      }
      final out = utf8.encode(s);
      res.headers.set('content-type', '$mime; charset=utf-8');
      res.headers.contentLength = out.length;
      res.add(out);
    } else {
      if (r.contentLength >= 0) res.headers.contentLength = r.contentLength;
      await res.addStream(r);
    }
    await res.close();
  }
}
