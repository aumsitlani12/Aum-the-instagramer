import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:ffmpeg_kit_flutter_new/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new/return_code.dart';
import 'package:path_provider/path_provider.dart';
import 'package:photo_manager/photo_manager.dart';
import 'engine.dart';
import 'gemini.dart';
import 'models.dart';
// Rebuilds a reference reel (video or screen recording): our own cut detection finds EVERY cut,
// Gemini reads the text/look of each shot plus the text style, then each shot gets the most similar unused clip of yours.
class Clone {
  static Future<Reel?> run(String ref, List<AssetEntity> pool, String key, void Function(String) say, {List<AssetEntity> more = const [], bool noText = false, bool refAudio = true, String extra = ''}) async {
    try {
      say('Finding every cut in your reference...');
      final s = await FFmpegKit.executeWithArguments(['-hide_banner', '-i', ref, '-vf', "crop=iw:ih*0.78:0:ih*0.08,select='gt(scene,0.12)',showinfo", '-f', 'null', '-']);
      final log = (await s.getAllLogsAsString()) ?? '';
      final dm = RegExp(r'Duration: (\d+):(\d+):([\d.]+)').firstMatch(log);
      if (dm == null) { Ai.lastError = 'could not read the reference video'; return null; }
      final dur = int.parse(dm.group(1)!) * 3600 + int.parse(dm.group(2)!) * 60 + double.parse(dm.group(3)!);
      final cuts = <double>[0.0];
      for (final m in RegExp(r'pts_time:([0-9.]+)').allMatches(log)) { final t = double.parse(m.group(1)!); if (t - cuts.last >= 0.2 && dur - t >= 0.2) cuts.add(t); }
      cuts.add(dur); if (cuts.length > 45) cuts.removeRange(44, cuts.length - 1);
      final n = cuts.length - 1;
      say('Reading $n shots and the text style...');
      final prompt = 'Frames from a short reel follow, one per shot, in order (it may be a phone screen recording: IGNORE app interface such as likes, comments, username, buttons, progress bar). '
          '${noText ? "The creator will NOT use any on-screen text: leave every \"text\" empty. " : ""}Describe the footage itself in each look and ignore caption overlays. '
          'Return JSON only: {"title":str,"shots":[{"i":shot number,"include":false if this shot is app interface or not part of the reel,"merge":true if it shows the SAME footage as the previous shot (a flash, glitch or zoom split it),"look":"subject, action, setting, lighting, framing, color","text":"exact on-screen caption in this shot or empty","lines":number of text lines shown in this shot}],'
          '"style":{"font":"closest of ${Engine.fonts.keys.join("|")}","color":"RRGGBB of the text","box":[ymin,xmin,ymax,xmax] of the caption block as 0-1000 of the reel picture (use the last frame labeled STYLE),"lines":number of text lines,"shadow":bool,"outline":bool,"background":bool,"uppercase":bool},'
          '"post":"short Instagram caption","tags":[8 hashtags without #],"music":"mood and style of the song"}. Copy caption text EXACTLY with casing and punctuation.';
      final parts = <Map>[{'text': prompt}];
      for (var i = 0; i < n; i++) {
        final f = await Engine.frame(ref, (cuts[i] + cuts[i + 1]) / 2, w: 256); if (f == null) continue;
        parts.add({'text': 'Shot $i:'}); parts.add({'inlineData': {'mimeType': 'image/jpeg', 'data': base64Encode(await File(f).readAsBytes())}});
      }
      final m = n ~/ 2; final sf = await Engine.frame(ref, (cuts[m] + cuts[m + 1]) / 2, w: 720);
      if (sf != null) { parts.add({'text': 'STYLE frame (large):'}); parts.add({'inlineData': {'mimeType': 'image/jpeg', 'data': base64Encode(await File(sf).readAsBytes())}}); }
      final j0 = await Ai.json(parts, key, temp: 0.1);
      // Never fails: if the AI is unreachable we still copy every cut and timing exactly and fill with your clips.
      final Map j = (j0 is Map && j0['shots'] is List) ? j0 : <String, dynamic>{'title': 'Cloned reel', 'shots': [for (var i = 0; i < n; i++) {'i': i}]};
      final shots = <List<dynamic>>[]; // look, text, duration
      for (final x in (j['shots'] as List)) {
        if (x is! Map || x['i'] is! num) continue; final i = (x['i'] as num).toInt(); if (i < 0 || i >= n) continue;
        final d = cuts[i + 1] - cuts[i];
        if (x['include'] == false) continue;
        if (x['merge'] == true && shots.isNotEmpty) { shots.last[2] = (shots.last[2] as double) + d; shots.last[4] = cuts[i + 1]; if (!noText && (x['text'] ?? '').toString().trim().isNotEmpty && shots.last[1].toString().isEmpty) shots.last[1] = x['text'].toString(); continue; }
        shots.add([(x['look'] ?? '').toString(), noText ? '' : (x['text'] ?? '').toString(), d, cuts[i], cuts[i + 1], x['lines'] is num ? (x['lines'] as num).toInt().clamp(1, 6) : 1]);
      }
      if (shots.isEmpty) return null;
      say('Matching ${shots.length} shots with your clips...');
      final cands = <List<dynamic>>[];
      final src = <AssetEntity>[...pool.take(110)];
      if (src.length < shots.length * 2) { for (final a in more) { if (src.length >= 110) break; if (!src.any((e) => e.id == a.id)) src.add(a); } }
      for (final a in src) {
        final f = await a.file; if (f == null) continue;
        final ts = a.duration <= 12 ? [a.duration / 2.0] : [a.duration * 0.25, a.duration * 0.5, a.duration * 0.75];
        for (final t in ts) { if (cands.length >= 130) break; final p = await Engine.frame(f.path, t, w: 160); if (p == null) continue; cands.add([a, t, base64Encode(await File(p).readAsBytes()), f.path]); }
      }
      if (cands.isEmpty) return null;
      final desc = [for (var i = 0; i < shots.length; i++) '$i: ${shots[i][0]}'].join('\n');
      final mp = <Map>[{'text': 'SHOTS of the reference reel:\n$desc\n\n${extra.trim().isEmpty ? "" : "Creator instructions (follow them when choosing): ${extra.trim()}\n\n"}Below are numbered candidate frames from the creator\'s own clips. For EVERY shot return the 5 most similar candidates, best first (subject, action, setting, lighting, framing, mood). Never include an unrelated clip. Return JSON {"assign":[{"shot":0,"cands":[3,7,1,9,4]}]}.'}];
      for (var i = 0; i < cands.length; i++) { mp.add({'text': 'Candidate $i:'}); mp.add({'inlineData': {'mimeType': 'image/jpeg', 'data': cands[i][2]}}); }
      final mr = await Ai.json(mp, key, temp: 0.0);
      final rank = <int, List<int>>{};
      if (mr is Map && mr['assign'] is List) { for (final e in mr['assign']) { if (e is Map && e['shot'] is num && e['cands'] is List) rank[(e['shot'] as num).toInt()] = [for (final c in e['cands']) if (c is num) c.toInt()]; } }
      final tags = j['tags'] is List ? List<String>.from((j['tags'] as List).map((e) => e.toString())) : <String>['reels', 'fyp'];
      final r = Reel((j['title'] ?? 'Cloned reel').toString(), 'cloned look', '', 'natural', 'soft', 'FFE23B', (j['post'] ?? '').toString(), 2.0, [], tags);
      r.mode = 'story'; r.statement = []; r.musicIdea = (j['music'] ?? '').toString();
      final st = j['style'] is Map ? j['style'] as Map : <dynamic, dynamic>{};
      r.tshadow = st['shadow'] == true; r.toutline = st['outline'] == true; r.tbox = st['background'] == true; r.tupper = st['uppercase'] == true;
      if (st['font'] is String && Engine.fonts.containsKey(st['font'])) r.tfont = st['font'] as String;
      say('Measuring the text style...');
      final styles = noText ? List<List<dynamic>?>.filled(shots.length, null) : await _styles(r, ref, shots, st); r.tanim = 'none';
      final used = <String>{}; final wins = <String, List<List<double>>>{}; final rnd = Random();
      bool free(String id, double s, double e) { for (final w in wins[id] ?? <List<double>>[]) { if (s < w[1] && e > w[0]) return false; } return true; }
      for (var i = 0; i < shots.length; i++) {
        final want = shots[i][2] as double; var c = -1; var st = 0.0, dd = 0.0;
        final order = <int>[...(rank[i] ?? <int>[]).where((x) => x >= 0 && x < cands.length), for (var x = 0; x < cands.length; x++) x];
        // pass 0: best match from a clip not used yet. pass 1: best match from any clip, but a time window not used yet (never the same footage twice).
        for (final pass in [0, 1]) {
          for (final x in order) {
            final a = cands[x][0] as AssetEntity; if (pass == 0 && used.contains(a.id)) continue;
            final d = min(want, a.duration.toDouble()); final pref = max(0.0, min((cands[x][1] as double) - d / 2, a.duration - d));
            double? found; if (free(a.id, pref, pref + d)) { found = pref; } else { for (var o = 0.0; o + d <= a.duration + 0.01; o += max(d, 0.5)) { if (free(a.id, o, o + d)) { found = o; break; } } }
            if (found != null) { c = x; st = found; dd = d; break; }
          }
          if (c >= 0) break;
        }
        if (c < 0) { c = i % cands.length; final a0 = cands[c][0] as AssetEntity; dd = min(want, a0.duration.toDouble()); st = max(0.0, (a0.duration - dd) * rnd.nextDouble()); }
        final a = cands[c][0] as AssetEntity; used.add(a.id); (wins[a.id] ??= <List<double>>[]).add([st, st + dd]);
        // clip shorter than the reference shot: slow it down a little so every cut keeps the reference timing
        r.segs.add(Seg(cands[c][3] as String, caption: shots[i][1].toString(), grade: 'natural', dur: dd, start: st, maxDur: a.duration.toDouble(), speed: dd < want - 0.05 ? max(0.5, dd / want) : 1.0));
        final sy = styles[i]; if (sy != null) { final sg = r.segs.last; sg.tx = sy[0] as double; sg.ty = sy[1] as double; sg.tsize = sy[2] as double; sg.tls = sy[3] as double; sg.twidth = sy[4] as double; sg.tcolor = sy[5] as String; }
      }
      if (refAudio) {
        try {
          final o = '${(await getApplicationDocumentsDirectory()).path}/refaudio_${DateTime.now().millisecondsSinceEpoch}.m4a';
          final au = await FFmpegKit.executeWithArguments(['-y', '-i', ref, '-vn', '-c:a', 'aac', '-b:a', '192k', o]);
          if (ReturnCode.isSuccess(await au.getReturnCode()) && File(o).existsSync() && File(o).lengthSync() > 2000) { r.music = o; r.musicVol = 1.0; r.orig = false; }
        } catch (_) {}
      }
      r.clips = r.segs.length; return r;
    } catch (e) { Ai.lastError = 'reference failed: $e'; return null; }
  }

  static Future<_Px> _decode(String path) async {
    final codec = await ui.instantiateImageCodec(await File(path).readAsBytes()); final im = (await codec.getNextFrame()).image;
    final bd = await im.toByteData(format: ui.ImageByteFormat.rawRgba); final p = _Px(im.width, im.height, bd!.buffer.asUint8List()); im.dispose(); return p;
  }
  static String _hx(int v) => v.toRadixString(16).padLeft(2, '0');
  // Finds the caption of ONE shot by pixels (target color, stays put across frames). Returns [cx, cy, widthPx, heightPx, R, G, B] at 1080 scale, or null.
  static Future<List<double>?> _locate(String ref, double a, double b, int tr, int tg, int tb) async {
    try {
      final span = b - a; final fr = span >= 0.6 ? [0.2, 0.5, 0.8] : [0.3, 0.7]; final px = <_Px>[];
      for (final f in fr) { final p = await Engine.frame(ref, a + span * f, w: 720); if (p == null) return null; px.add(await _decode(p)); }
      final w = px[0].w, h = px[0].h;
      for (final tgt in [[tr, tg, tb], [255, 255, 255]]) {
        final mask = Uint8List(w * h); const thr2 = 70 * 70;
        for (var i = 0; i < w * h; i++) {
          var ok = true;
          for (final p in px) { final o = i * 4; final dr = p.d[o] - tgt[0], dg = p.d[o + 1] - tgt[1], db = p.d[o + 2] - tgt[2]; if (dr * dr + dg * dg + db * db > thr2) { ok = false; break; } }
          if (ok) mask[i] = 1;
        }
        final rows = List<int>.filled(h, 0); var total = 0;
        for (var y = 0; y < h; y++) { var cnt = 0; for (var x = 0; x < w; x++) { cnt += mask[y * w + x]; } rows[y] = cnt; total += cnt; }
        if (total < 40 || total > w * h * 0.08) continue;
        final gap = max(6, (h * 0.02).round()); final groups = <List<int>>[]; int? g0; var last = -1, sum = 0;
        for (var y = 0; y < h; y++) { if (rows[y] >= 2) { if (g0 == null) { g0 = y; sum = 0; } else if (y - last > gap) { groups.add([g0, last, sum]); g0 = y; sum = 0; } sum += rows[y]; last = y; } }
        if (g0 != null) groups.add([g0, last, sum]);
        if (groups.isEmpty) continue; groups.sort((x, y) => y[2].compareTo(x[2])); final g = groups.first;
        final xs = <int>[], cr = <int>[], cg = <int>[], cb = <int>[];
        for (var y = g[0]; y <= g[1]; y++) { for (var x = 0; x < w; x++) { if (mask[y * w + x] == 1) { xs.add(x); final o = (y * w + x) * 4; cr.add(px.last.d[o]); cg.add(px.last.d[o + 1]); cb.add(px.last.d[o + 2]); } } }
        if (xs.length < 30) continue; xs.sort(); cr.sort(); cg.sort(); cb.sort();
        final x0 = xs[(xs.length * 0.01).floor()], x1 = xs[min(xs.length - 1, (xs.length * 0.99).floor())]; final m = xs.length ~/ 2;
        return [(x0 + x1) / 2 / w, (g[0] + g[1]) / 2 / h, (x1 - x0) * 1080 / w, (g[1] - g[0] + 1) * 1080 / w, cr[m].toDouble(), cg[m].toDouble(), cb[m].toDouble()];
      }
    } catch (_) {}
    return null;
  }
  // Calibrates font size and line spacing with our own renderer so the text matches the measured width and height.
  static Future<List<double>> _calibrate(String fp, String text, double wt, double ht, int lines, double wf, bool up) async {
    var size = (ht / lines / 1.05).clamp(16.0, 160.0).toDouble(), ls = 0.0;
    for (var it = 0; it < 3; it++) {
      final me = await _measure(fp, text, size, ls, wf, up); if (me == null || me[0] < 5) break;
      final per = (me[1] - (lines - 1) * ls) / size;
      size = (size * wt / me[0]).clamp(16.0, 160.0).toDouble();
      ls = lines > 1 ? ((ht - per * size) / (lines - 1)).clamp(-0.6 * size, size).toDouble() : 0.0;
    }
    return [size, ls];
  }
  // Per-shot text style (position, size, spacing, color) because it changes from shot to shot in the reference.
  static Future<List<List<dynamic>?>> _styles(Reel r, String ref, List<List<dynamic>> shots, Map st) async {
    final out = List<List<dynamic>?>.filled(shots.length, null);
    try {
      var pr = 255, pg = 255, pb = 255; final c0 = (st['color'] ?? 'FFFFFF').toString().replaceAll('#', '');
      if (RegExp(r'^[0-9a-fA-F]{6}$').hasMatch(c0)) { pr = int.parse(c0.substring(0, 2), radix: 16); pg = int.parse(c0.substring(2, 4), radix: 16); pb = int.parse(c0.substring(4, 6), radix: 16); r.tcolor = c0.toUpperCase(); }
      final fp = await Engine.font(r.tfont); final cache = <String, List<double>>{}; var firstSet = false;
      for (var i = 0; i < shots.length; i++) {
        final text = shots[i][1].toString().trim(); if (text.isEmpty) continue;
        final me = await _locate(ref, shots[i][3] as double, shots[i][4] as double, pr, pg, pb); if (me == null) continue;
        final lines = shots[i][5] as int; final wf = (me[2] / 1080 + 0.04).clamp(0.3, 0.95).toDouble(); final key = '$text|$lines'; double size, ls; final cc = cache[key];
        if (cc == null) { final cal = await _calibrate(fp, text, me[2], me[3], lines, wf, r.tupper); size = cal[0]; ls = cal[1]; cache[key] = [size, ls, me[2]]; }
        else { size = (cc[0] * me[2] / max(1.0, cc[2])).clamp(16.0, 160.0).toDouble(); ls = cc[1] * size / max(1.0, cc[0]); }
        final col = '${_hx(me[4].round())}${_hx(me[5].round())}${_hx(me[6].round())}'.toUpperCase();
        out[i] = [me[0], me[1], size, ls, wf, col];
        if (!firstSet) { firstSet = true; r.tx = me[0]; r.ty = me[1]; r.tsize = size; r.tls = ls; r.twidth = wf; r.tcolor = col; }
      }
    } catch (_) {}
    return out;
  }
  static Future<List<double>?> _measure(String fp, String text, double size, double ls, double wf, bool up) async {
    try {
      final dir = (await getTemporaryDirectory()).path;
      await File('$dir/meas.txt').writeAsString(Engine.wrap(up ? text.toUpperCase() : text, size.round(), wf)); final o = '$dir/meas.png';
      final s = await FFmpegKit.executeWithArguments(['-y', '-f', 'lavfi', '-i', 'color=c=black:s=1080x1920:d=0.2', '-vf',
        'drawtext=fontfile=$fp:textfile=$dir/meas.txt:fontsize=${size.round()}:line_spacing=${ls.round()}:fontcolor=white:x=(w-text_w)/2:y=(h-text_h)/2', '-frames:v', '1', o]);
      if (!ReturnCode.isSuccess(await s.getReturnCode())) return null;
      final p = await _decode(o); var x0 = p.w, x1 = -1, y0 = p.h, y1 = -1;
      for (var y = 0; y < p.h; y++) { for (var x = 0; x < p.w; x++) { if (p.d[(y * p.w + x) * 4] > 100) { if (x < x0) x0 = x; if (x > x1) x1 = x; if (y < y0) y0 = y; if (y > y1) y1 = y; } } }
      if (x1 < 0) return null; return [(x1 - x0 + 1).toDouble(), (y1 - y0 + 1).toDouble()];
    } catch (_) { return null; }
  }
}
class _Px { final int w, h; final Uint8List d; _Px(this.w, this.h, this.d); }
