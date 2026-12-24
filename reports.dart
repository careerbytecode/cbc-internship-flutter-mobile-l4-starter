// The 10 reports users sent about the Level 3 app (reports.dart). Each check returns true when the app behaves right.
// Run them with  python reports.py  (all) or  python reports.py B3  (one): it runs  dart run reports.dart  for you.
// dart run reports.dart --list  prints id | real bug or not | what the user wrote.
import 'dart:convert';
import 'dart:io';
import 'lib/auth.dart';
import 'lib/check.dart';
import 'lib/core.dart';
import 'lib/obs.dart';
import 'lib/store.dart';
import 'lib/web.dart' as web;

const key = 'report-key-for-tests-only';
final good = <String, Object>{'staff': staff[0], 'day': days[0], 'time': '10:00'};

/// An empty folder for one report, so old answers never mix in.
String fresh(String name) {
  final d = Directory('data/rep-$name');
  if (d.existsSync()) d.deleteSync(recursive: true);
  d.createSync(recursive: true);
  return d.path;
}

Future<(int, String)> call(HttpServer s, String method, String path, String? body, String? k) async {
  final c = HttpClient();
  try {
    final rq = await c.openUrl(method, Uri.parse('http://127.0.0.1:${s.port}$path'));
    if (k != null) rq.headers.set('X-API-Key', k);
    if (body != null) rq.write(body);
    final rs = await rq.close();
    return (rs.statusCode, await rs.transform(utf8.decoder).join());
  } finally {
    c.close();
  }
}

Future<bool> exact() async {          // B1: a choice must match exactly ("A" is not "Anu")
  final (_, errs) = validate({...good, 'staff': 'A'}, fields);
  return errs.isNotEmpty;
}

Future<bool> page() async {           // B2: whatever a user typed (even a field name) shows as text
  final s = await web.start(0, sha256Hex(key), 30, fresh('B2'));
  try { return !(await call(s, 'GET', '/check?staff=${staff[0]}&day=${days[0]}&time=10:00&%3Cb%3Ex%3C%2Fb%3E=1', null, null)).$2.contains('<b>x</b>'); }
  finally { await s.close(force: true); }
}

Future<bool> noKey() async {          // B3: no APP_KEY set must never mean "no key needed"
  final s = await web.start(0, keyHash(''), 30, fresh('B3'));
  try { return (await call(s, 'GET', '/api/recent', null, null)).$1 == 401; }
  finally { await s.close(force: true); }
}

Future<bool> window() async {         // B4: 30 calls, the 31st waits, and a minute later the key works again
  final rl = RateLimit(30, 60000);
  for (var i = 0; i < 30; i++) { if (!rl.allow('k', 0)) return false; }
  return !rl.allow('k', 1000) && rl.allow('k', 61000);
}

Future<bool> pattern() async {        // B5: a label is plain text, never a pattern
  final st = Store('${fresh('B5')}/answers.jsonl');
  st.add(good, {'label': 'free'}); st.add(good, {'label': 'taken'});
  return st.count('.*') == 0 && st.count('free') == 1;
}

Future<bool> newest() async {         // B6: Last answers = the newest first
  final st = Store('${fresh('B6')}/answers.jsonl');
  for (var k = 0; k < 3; k++) { st.add(good, {'label': 'free'}); }
  return st.recent(1).first['id'] == 3;
}

Future<bool> errors() async {         // B7: only 5xx are server errors
  final o = Obs('${fresh('B7')}/app.log');
  o.record('GET', '/nope', 404, 1.0); o.record('POST', '/api/predict', 400, 1.0);
  return o.metrics()['errors'] == 0;
}

Future<bool> leak() async {           // B8: a crash shows a plain message, never the error text
  final s = await web.start(0, sha256Hex(key), 30, fresh('B8')); final real = web.predictor;
  web.predictor = (x) => throw StateError('db password hunter2 at /srv/app/data');
  try {
    final (st, body) = await call(s, 'POST', '/api/predict', jsonEncode(good), key);
    return st == 500 && !body.contains('hunter2') && !body.contains('Bad state');
  } finally { web.predictor = real; await s.close(force: true); }
}

Future<bool> limit() async {          // N1: the 31st call in a minute gets 429 (that is the rule, not a bug)
  final s = await web.start(0, sha256Hex(key), 30, fresh('N1'));
  try {
    final got = [for (var i = 0; i < 31; i++) (await call(s, 'POST', '/api/predict', jsonEncode(good), key)).$1];
    return got[29] == 200 && got[30] == 429;
  } finally { await s.close(force: true); }
}

Future<bool> big() async {            // N2: a body over 4,096 bytes gets 413 (that is the rule, not a bug)
  final s = await web.start(0, sha256Hex(key), 30, fresh('N2'));
  try { return (await call(s, 'POST', '/api/predict', 'x' * 20000, key)).$1 == 413; }
  finally { await s.close(force: true); }
}

final reports = <(String, bool, String, Future<bool> Function())>[
  ('B1', true, 'I typed just A as the staff name and it was taken as Anu', exact),
  ('B2', true, 'A field named <b>x</b> showed bold text on the form page', page),
  ('B3', true, 'Our test server had no APP_KEY and a call without a key got 200', noKey),
  ('B4', true, 'After 30 calls my key stayed blocked, even an hour later', window),
  ('B5', true, 'The count for the label .* gave every row', pattern),
  ('B6', true, 'Last answers shows the oldest answers, not the newest', newest),
  ('B7', true, '/metrics says errors but the server never failed', errors),
  ('B8', true, 'A crash showed an error with a password in it', leak),
  ('N1', false, 'My 31st call in one minute got 429', limit),
  ('N2', false, 'I sent 20,000 bytes and got 413', big),
];

Future<void> main(List<String> a) async {
  if (a.length == 1 && a[0] == '--list') {
    for (final (id, real, said, _) in reports) { print('$id | ${real ? 'real' : 'rule'} | $said'); }
    exit(0);
  }
  final ids = a.isEmpty ? [for (final r in reports) r.$1] : a;
  var all = true;
  for (final id in ids) {
    final r = reports.where((x) => x.$1 == id).firstOrNull;
    if (r == null) { print('no report $id'); exit(2); }
    var ok = false;
    try { ok = await r.$4(); } catch (_) { ok = false; }
    all = all && ok;
    print('${ok ? 'OK   ' : 'BUG  '}$id');
  }
  exit(all ? 0 : 1);
}
