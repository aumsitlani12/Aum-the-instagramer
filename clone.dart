import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:ffmpeg_kit_flutter_new/ffmpeg_kit.dart';
import 'package:photo_manager/photo_manager.dart';
import 'engine.dart';
import 'gemini.dart';
import 'models.dart';
// Rebuilds a reference reel (video or screen recording): our own cut detection finds EVERY cut,
// Gemini reads the text/look of each shot plus the text style, then each shot gets the most similar unused clip of yours.
class Clone {
  static Future<Reel?> run(String ref, List<AssetEntity> pool, String key, void Function(String) say) async {
    try {
      say('Finding every cut in your reference...');
      final s = await FFmpegKit.executeWithArguments(['-hide_banner', '-i', ref, '-vf', "crop=iw:ih*0.78:0:ih*0.08,select='gt(scene,0.12)',showinfo", '-f', 'null', '-']);
      final log = (await s.getAllLogsAsString()) ?? '';
      final dm = RegExp(r'Duration: (\d+):(\d+):([\d.]+)').firstMatch(log);
      if (dm == null) { Ai.lastError = 'could not read the reference video'; return null; }
      final dur = int.parse(dm.group(1)!) * 3600 + int.parse(dm.group(2)!) * 60 + double.parse(dm.group(3)!);
      final cuts = <double>[0.0];
      for (final m in RegExp(r'pts_time:([0-9.]+)').allMatches(log)) { final t = double.parse(m.group(1)!); if (t - cuts.last >= 0.3 && dur - t >= 0.3) cuts.add(t); }
      cuts.add(dur); if (cuts.length > 45) cuts.removeRange(44, cuts.length - 1);
      final n = cuts.length - 1;
      say('Reading $n shots and the text style...');
      final prompt = 'Frames from a short reel follow, one per shot, in order (it may be a phone screen recording: IGNORE app interface such as likes, comments, username, buttons, progress bar). '
          'Return JSON only: {"title":str,"shots":[{"i":shot number,"include":false if this shot is app interface or not part of the reel,"merge":true if it shows the SAME footage as the previous shot (a flash, glitch or zoom split it),"look":"subject, action, setting, lighting, framing, color","text":"exact on-screen caption in this shot or empty"}],'
          '"style":{"font":"closest of ${Engine.fonts.keys.join("|")}","color":"RRGGBB of the text","box":[ymin,xmin,ymax,xmax] of the caption block as 0-1000 of the reel picture (use the last frame labeled STYLE),"lines":number of text lines,"shadow":bool,"outline":bool,"background":bool,"uppercase":bool},'
          '"post":"short Instagram caption","tags":[8 hashtags without #],"music":"mood and style of the song"}. Copy caption text EXACTLY with casing and punctuation.';
      final parts = <Map>[{'text': prompt}];
      for (var i = 0; i < n; i++) {
        final f = await Engine.frame(ref, (cuts[i] + cuts[i + 1]) / 2, w: 256); if (f == null) continue;
        parts.add({'text': 'Shot $i:'}); parts.add({'inlineData': {'mimeType': 'image/jpeg', 'data': base64Encode(await File(f).readAsBytes())}});
      }
      final m = n ~/ 2; final sf = await Engine.frame(ref, (cuts[m] + cuts[m + 1]) / 2, w: 720);
      if (sf != null) { parts.add({'text': 'STYLE frame (large):'}); parts.add({'inlineData': {'mimeType': 'image/jpeg', 'data': base64Encode(await File(sf).readAsBytes())}}); }
      final j = await Ai.json(parts, key, temp: 0.1);
      if (j is! Map || j['shots'] is! List) return null;
      final shots = <List<dynamic>>[]; // look, text, duration
      for (final x in (j['shots'] as List)) {
        if (x is! Map || x['i'] is! num) continue; final i = (x['i'] as num).toInt(); if (i < 0 || i >= n) continue;
        final d = cuts[i + 1] - cuts[i];
        if (x['include'] == false) continue;
        if (x['merge'] == true && shots.isNotEmpty) { shots.last[2] = (shots.last[2] as double) + d; if ((x['text'] ?? '').toString().trim().isNotEmpty && shots.last[1].toString().isEmpty) shots.last[1] = x['text'].toString(); continue; }
        shots.add([(x['look'] ?? '').toString(), (x['text'] ?? '').toString(), d]);
      }
      if (shots.isEmpty) return null;
      say('Matching ${shots.length} shots with your clips...');
      final cands = <List<dynamic>>[];
      for (final a in pool.take(110)) {
        final f = await a.file; if (f == null) continue;
        final ts = a.duration <= 12 ? [a.duration / 2.0] : [a.duration * 0.25, a.duration * 0.5, a.duration * 0.75];
        for (final t in ts) { if (cands.length >= 130) break; final p = await Engine.frame(f.path, t, w: 160); if (p == null) continue; cands.add([a, t, base64Encode(await File(p).readAsBytes()), f.path]); }
      }
      if (cands.isEmpty) return null;
      final desc = [for (var i = 0; i < shots.length; i++) '$i: ${shots[i][0]}'].join('\n');
      final mp = <Map>[{'text': 'SHOTS of the reference reel:\n$desc\n\nBelow are numbered candidate frames from the creator\'s own clips. For EVERY shot return the 5 most similar candidates, best first (subject, action, setting, lighting, framing, mood). Never include an unrelated clip. Return JSON {"assign":[{"shot":0,"cands":[3,7,1,9,4]}]}.'}];
      for (var i = 0; i < cands.length; i++) { mp.add({'text': 'Candidate $i:'}); mp.add({'inlineData': {'mimeType': 'image/jpeg', 'data': cands[i][2]}}); }
      final mr = await Ai.json(mp, key, temp: 0.0);
      final rank = <int, List<int>>{};
      if (mr is Map && mr['assign'] is List) { for (final e in mr['assign']) { if (e is Map && e['shot'] is num && e['cands'] is List) rank[(e['shot'] as num).toInt()] = [for (final c in e['cands']) if (c is num) c.toInt()]; } }
      final tags = j['tags'] is List ? List<String>.from((j['tags'] as List).map((e) => e.toString())) : <String>['reels', 'fyp'];
      final r = Reel((j['title'] ?? 'Cloned reel').toString(), 'cloned look', '', 'natural', 'soft', 'FFE23B', (j['post'] ?? '').toString(), 2.0, [], tags);
      r.mode = 'story'; r.statement = []; r.musicIdea = (j['music'] ?? '').toString();
      final st = j['style'] is Map ? j['style'] as Map : <dynamic, dynamic>{};
      if (st['font'] is String && Engine.fonts.containsKey(st['font'])) r.tfont = st['font'] as String;
      final col = (st['color'] ?? '').toString().replaceAll('#', '');
      if (RegExp(r'^[0-9a-fA-F]{6}$').hasMatch(col)) r.tcolor = col.toUpperCase();
      r.tshadow = st['shadow'] == true; r.toutline = st['outline'] == true; r.tbox = st['background'] == true; r.tupper = st['uppercase'] == true;
      if (st['box'] is List && (st['box'] as List).length == 4) {
        final b = [for (final v in st['box']) (v as num).toDouble()]; final lines = max(1, ((st['lines'] ?? 1) as num).toInt());
        r.tx = (b[1] + b[3]) / 2000; r.ty = (b[0] + b[2]) / 2000;
        r.tsize = ((b[2] - b[0]) / 1000 * 1920 / (0.95 + 1.25 * (lines - 1))).clamp(24.0, 120.0).toDouble(); r.twidth = ((b[3] - b[1]) / 1000 + 0.06).clamp(0.3, 0.95).toDouble();
      }
      final used = <String>{}; String idOf(int c) => (cands[c][0] as AssetEntity).id;
      for (var i = 0; i < shots.length; i++) {
        var c = -1;
        for (final x in (rank[i] ?? <int>[])) { if (x >= 0 && x < cands.length && !used.contains(idOf(x))) { c = x; break; } }
        if (c < 0) { for (var x = 0; x < cands.length; x++) { if (!used.contains(idOf(x))) { c = x; break; } } }
        if (c < 0) c = (rank[i] ?? <int>[]).isNotEmpty ? rank[i]!.first.clamp(0, cands.length - 1) : i % cands.length;
        used.add(idOf(c));
        final a = cands[c][0] as AssetEntity; final t = cands[c][1] as double; final dd = min(shots[i][2] as double, a.duration.toDouble());
        r.segs.add(Seg(cands[c][3] as String, caption: shots[i][1].toString(), grade: 'natural', dur: dd, start: max(0.0, min(t - dd / 2, a.duration - dd)), maxDur: a.duration.toDouble()));
      }
      r.clips = r.segs.length; return r;
    } catch (e) { Ai.lastError = 'reference failed: $e'; return null; }
  }
}
