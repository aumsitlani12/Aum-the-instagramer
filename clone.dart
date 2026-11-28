import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:ffmpeg_kit_flutter_new/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new/return_code.dart';
import 'package:path_provider/path_provider.dart';
import 'package:photo_manager/photo_manager.dart';
import 'engine.dart';
import 'gemini.dart';
import 'models.dart';
// Rebuilds a reference reel (a screen recording of it) shot by shot using the creator's own most similar clips.
class Clone {
  static Future<Reel?> run(String ref, List<AssetEntity> pool, String key, void Function(String) say) async {
    try {
      final dir = (await getTemporaryDirectory()).path; final small = '$dir/ref_small.mp4';
      final s = await FFmpegKit.executeWithArguments(['-y', '-i', ref, '-an', '-vf', 'scale=360:-2,fps=12', '-c:v', 'libx264', '-crf', '32', '-preset', 'ultrafast', small]);
      if (!ReturnCode.isSuccess(await s.getReturnCode())) { Ai.lastError = 'could not read the reference video'; return null; }
      const prompt = 'This is a phone screen recording of an Instagram reel. IGNORE the app interface (likes, comments, username, follow button, Use template, progress bar). Split the REEL ITSELF into shots in order (a new shot = a visual cut; a held shot is one shot). '
          'Return JSON only: {"title":str,"shots":[{"start":seconds in the recording,"end":seconds,"look":"what is on screen: subject, action, setting, lighting, framing, color","text":"exact on-screen caption during this shot, or empty","textPos":"top|mid|low","sameAs":index of an earlier shot showing the same footage, or null}],'
          '"font":"serif|sans","textColor":"white|yellow","post":"short Instagram caption","tags":[8 hashtags without #],"music":"mood of the song and its style"}. Copy the caption text EXACTLY, keep its casing and punctuation.';
      say('Studying your reference reel...');
      final j = await Ai.json([{'text': prompt}, {'inlineData': {'mimeType': 'video/mp4', 'data': base64Encode(await File(small).readAsBytes())}}], key, temp: 0.2);
      if (j is! Map || j['shots'] is! List) return null;
      final shots = <Map>[for (final x in (j['shots'] as List)) if (x is Map && x['start'] is num && x['end'] is num) x];
      if (shots.isEmpty) return null;
      say('Looking through your clips for matching shots...');
      final cands = <List<dynamic>>[];
      for (final a in pool.take(40)) {
        final f = await a.file; if (f == null) continue;
        final ts = a.duration <= 12 ? [a.duration / 2.0] : [a.duration * 0.25, a.duration * 0.5, a.duration * 0.75];
        for (final t in ts) {
          if (cands.length >= 48) break;
          final p = await Engine.frame(f.path, t, w: 256); if (p == null) continue;
          cands.add([a, t, base64Encode(await File(p).readAsBytes()), f.path]);
        }
      }
      if (cands.isEmpty) return null;
      final desc = [for (var i = 0; i < shots.length; i++) '$i: ${shots[i]['look']}${shots[i]['sameAs'] is num ? " (same footage as shot ${shots[i]['sameAs']})" : ""}'].join('\n');
      final parts = <Map>[{'text': 'SHOTS of the reference reel:\n$desc\n\nBelow are numbered candidate frames from the creator\'s own clips. Assign EVERY shot the candidate that looks most similar (subject, action, setting, lighting, framing, mood). Reuse a candidate only if the shot says same footage as another shot, or nothing else fits. Never choose an unrelated clip; if nothing is close, pick the most suitable one. Return JSON {"assign":[{"shot":0,"cand":0}]} with one entry per shot.'}];
      for (var i = 0; i < cands.length; i++) { parts.add({'text': 'Candidate $i:'}); parts.add({'inlineData': {'mimeType': 'image/jpeg', 'data': cands[i][2]}}); }
      final m = await Ai.json(parts, key, temp: 0.0);
      final asg = <int, int>{};
      if (m is Map && m['assign'] is List) { for (final e in m['assign']) { if (e is Map && e['shot'] is num && e['cand'] is num) asg[(e['shot'] as num).toInt()] = (e['cand'] as num).toInt(); } }
      final tags = j['tags'] is List ? List<String>.from((j['tags'] as List).map((e) => e.toString())) : <String>['reels', 'fyp'];
      final r = Reel((j['title'] ?? 'Cloned reel').toString(), 'cloned look', '', 'natural', j['textColor'] == 'yellow' ? 'yellow' : 'soft', 'FFE23B', (j['post'] ?? '').toString(), 2.0, [], tags);
      r.mode = 'story'; r.font = j['font'] == 'serif' ? 'serif' : 'sans'; r.musicIdea = (j['music'] ?? '').toString(); r.statement = [];
      var low = 0, top = 0, mid = 0;
      for (var i = 0; i < shots.length; i++) {
        final sh = shots[i];
        final d = ((sh['end'] as num).toDouble() - (sh['start'] as num).toDouble()).clamp(0.5, 20.0).toDouble();
        final same = sh['sameAs'] is num ? (sh['sameAs'] as num).toInt() : -1;
        var ci = (same >= 0 && asg.containsKey(same)) ? asg[same]! : (asg[i] ?? (i % cands.length));
        if (ci < 0 || ci >= cands.length) ci = i % cands.length;
        final a = cands[ci][0] as AssetEntity; final t = cands[ci][1] as double; final dd = min(d, a.duration.toDouble());
        r.segs.add(Seg(cands[ci][3] as String, caption: (sh['text'] ?? '').toString(), grade: 'natural', dur: dd, start: max(0.0, min(t - dd / 2, a.duration - dd)), maxDur: a.duration.toDouble()));
        if ((sh['text'] ?? '').toString().trim().isNotEmpty) { final tp = sh['textPos']; if (tp == 'top') { top++; } else if (tp == 'low') { low++; } else { mid++; } }
      }
      r.capPos = top > low && top > mid ? 'top' : (mid > low ? 'mid' : 'low'); r.clips = r.segs.length;
      return r;
    } catch (e) { Ai.lastError = 'reference failed: $e'; return null; }
  }
}
