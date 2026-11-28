import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:ffmpeg_kit_flutter_new/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new/return_code.dart';
import 'package:file_picker/file_picker.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'engine.dart';
class Face {
  // Lets the user pick 3-5 selfies; saves small copies on the phone.
  static Future<int> setup() async {
    final r = await FilePicker.platform.pickFiles(type: FileType.image, allowMultiple: true);
    if (r == null) return 0;
    final dir = (await getApplicationDocumentsDirectory()).path; final out = <String>[];
    for (final f in r.files.take(5)) {
      if (f.path == null) continue;
      final o = '$dir/me_${out.length}.jpg';
      final s = await FFmpegKit.executeWithArguments(['-y', '-i', f.path!, '-vf', 'scale=512:-2', '-q:v', '3', o]);
      if (ReturnCode.isSuccess(await s.getReturnCode())) out.add(o);
    }
    final p = await SharedPreferences.getInstance();
    await p.setStringList('me', out); await p.remove('mine'); await p.remove('notmine');
    return out.length;
  }
  static Future<Set<int>?> _ask(List<Map> parts, String key) async {
    for (var t = 0; t < 2; t++) {
      try {
        final res = await http.post(Uri.parse('https://generativelanguage.googleapis.com/v1beta/models/gemini-2.5-flash:generateContent?key=$key'),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({'contents': [{'parts': parts}], 'generationConfig': {'responseMimeType': 'application/json', 'temperature': 0}})).timeout(const Duration(seconds: 50));
        if (res.statusCode == 200) {
          final txt = jsonDecode(res.body)['candidates'][0]['content']['parts'][0]['text'].toString().replaceAll(RegExp(r'```json|```'), '').trim();
          return Set<int>.from((jsonDecode(txt)['match'] as List).map((e) => (e as num).toInt()));
        }
      } catch (_) {}
      await Future.delayed(const Duration(seconds: 5));
    }
    return null;
  }
  // Returns clips where the user appears. Empty list = not set up or AI unavailable (caller falls back).
  static Future<List<AssetEntity>> mine(List<AssetEntity> all, String key, void Function(String) say) async {
    final p = await SharedPreferences.getInstance();
    final refs = (p.getStringList('me') ?? []).where((x) => File(x).existsSync()).toList();
    if (refs.isEmpty || key.isEmpty) return [];
    final yes = (p.getStringList('mine') ?? []).toSet(), no = (p.getStringList('notmine') ?? []).toSet();
    final todo = all.where((a) => !yes.contains(a.id) && !no.contains(a.id)).toList();
    final refB = [for (final r in refs) base64Encode(await File(r).readAsBytes())];
    for (var i = 0; i < todo.length; i += 8) {
      final batch = todo.sublist(i, min(i + 8, todo.length));
      say('Finding clips of you ${min(i + 8, todo.length)}/${todo.length}...');
      final parts = <Map>[{'text': 'The first ${refB.length} images are reference photos of one person (the creator). Then numbered candidate frames follow. Return JSON {"match":[numbers of candidates where the creator clearly appears as a main subject]}. Be strict: other people must not match.'}];
      for (final b in refB) parts.add({'inlineData': {'mimeType': 'image/jpeg', 'data': b}});
      final sent = <int>[];
      for (var j = 0; j < batch.length; j++) {
        final f = await batch[j].file; if (f == null) continue;
        final t = await Engine.frame(f.path, batch[j].duration / 2.0, w: 384); if (t == null) continue;
        parts.add({'text': 'Candidate ${j + 1}:'}); parts.add({'inlineData': {'mimeType': 'image/jpeg', 'data': base64Encode(await File(t).readAsBytes())}}); sent.add(j);
      }
      final ok = await _ask(parts, key);
      if (ok == null) break;
      for (final j in sent) { if (ok.contains(j + 1)) { yes.add(batch[j].id); } else { no.add(batch[j].id); } }
      await p.setStringList('mine', yes.toList()); await p.setStringList('notmine', no.toList());
    }
    return all.where((a) => yes.contains(a.id)).toList();
  }
}
