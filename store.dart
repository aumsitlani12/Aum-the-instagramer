import 'dart:convert';
import 'dart:io';
import 'package:path_provider/path_provider.dart';
import 'engine.dart';
import 'models.dart';
// Every reel is saved as a draft project (JSON + thumbnail) in the app's private folder.
class Store {
  static Future<Directory> _dir() async {
    final d = Directory('${(await getApplicationDocumentsDirectory()).path}/projects');
    if (!d.existsSync()) d.createSync(recursive: true);
    return d;
  }
  static Future<void> save(Reel r) async {
    try {
      if (r.id.isEmpty) r.id = DateTime.now().millisecondsSinceEpoch.toString();
      r.updated = DateTime.now().millisecondsSinceEpoch;
      final d = await _dir(); await File('${d.path}/${r.id}.json').writeAsString(jsonEncode(r.toMap()));
      final jpg = File('${d.path}/${r.id}.jpg');
      if (!jpg.existsSync() && r.segs.isNotEmpty) { final t = await Engine.frame(r.segs.first.path, r.segs.first.start, w: 200); if (t != null) await File(t).copy(jpg.path); }
    } catch (_) {}
  }
  static Future<List<Reel>> list() async {
    final out = <Reel>[];
    try { for (final f in (await _dir()).listSync()) { if (f.path.endsWith('.json')) { try { out.add(Reel.load(jsonDecode(await File(f.path).readAsString()) as Map)); } catch (_) {} } } } catch (_) {}
    out.sort((a, b) => b.updated.compareTo(a.updated)); return out;
  }
  static Future<void> delete(String id) async {
    try { final d = await _dir(); for (final e in ['json', 'jpg']) { final f = File('${d.path}/$id.$e'); if (f.existsSync()) f.deleteSync(); } } catch (_) {}
  }
  static Future<String> thumb(String id) async => '${(await _dir()).path}/$id.jpg';
}
