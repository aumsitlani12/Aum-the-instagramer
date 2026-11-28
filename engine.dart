import 'dart:io';
import 'dart:math';
import 'package:ffmpeg_kit_flutter_new/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new/ffprobe_kit.dart';
import 'package:ffmpeg_kit_flutter_new/return_code.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'models.dart';
class Engine {
  static const grades = {
    'natural': 'eq=contrast=1.05:saturation=1.1:brightness=-0.03',
    'punch': 'eq=contrast=1.15:saturation=1.3,unsharp=5:5:0.6',
    'cinematic': 'curves=preset=cross_process,eq=saturation=1.1',
    'moody': 'eq=contrast=1.2:brightness=-0.04:saturation=0.85',
    'warm': 'colorbalance=rs=0.1:bs=-0.1,eq=saturation=1.2',
  };
  static const _serif = 'https://github.com/google/fonts/raw/main/ofl/playfairdisplay/PlayfairDisplay%5Bwght%5D.ttf';
  static Future<String> font(String k) async {
    final dir = await getTemporaryDirectory(); final base = File('${dir.path}/f.ttf');
    if (!base.existsSync()) await base.writeAsBytes((await rootBundle.load('assets/font.ttf')).buffer.asUint8List());
    if (k != 'serif') return base.path;
    final f = File('${(await getApplicationDocumentsDirectory()).path}/font_serif.ttf');
    if (f.existsSync() && f.lengthSync() > 20000) return f.path;
    try {
      final r = await http.get(Uri.parse(_serif)).timeout(const Duration(seconds: 20));
      if (r.statusCode == 200 && r.bodyBytes.length > 20000) { await f.writeAsBytes(r.bodyBytes); return f.path; }
    } catch (_) {}
    return base.path;
  }
  static Future<String?> frame(String path, double t, {int w = 360}) async {
    try {
      final dir = await getTemporaryDirectory(); final o = '${dir.path}/th_${path.hashCode}_${(t * 10).round()}_$w.jpg';
      final s = await FFmpegKit.executeWithArguments(['-y', '-ss', '$t', '-i', path, '-frames:v', '1', '-vf', 'scale=$w:-2', '-q:v', '4', o]);
      return ReturnCode.isSuccess(await s.getReturnCode()) && File(o).existsSync() ? o : null;
    } catch (_) { return null; }
  }
  static Future<bool> hasAudio(String path) async {
    try {
      final info = await (await FFprobeKit.getMediaInformation(path)).getMediaInformation();
      return info?.getStreams().any((s) => s.getType() == 'audio') ?? false;
    } catch (_) { return false; }
  }
  static int level = 0; // 0 full, 1 safe, 2 bare (no captions or sound)
  static Future<String> render(Reel r) async {
    for (var l = 0; l < 3; l++) { try { final p = await _run(r, l); level = l; return p; } catch (_) {} }
    throw 'Could not render. Try replacing the clips.';
  }
  static String _wrap(String t, int sz) {
    final cpl = max(10, (1800 / sz).floor()); final lines = <String>[]; var cur = '';
    for (final w in t.trim().split(RegExp(r'\s+'))) { if (cur.isEmpty) { cur = w; } else if (cur.length + 1 + w.length <= cpl) { cur += ' $w'; } else { lines.add(cur); cur = w; } }
    if (cur.isNotEmpty) lines.add(cur); return lines.join('\n');
  }
  static String _cap(Reel r, Seg? s, String fontPath, String tf, double a, double b, int sz, int lv) {
    final c = '0x${r.accent}';
    final st = {'soft': 'fontcolor=white:borderw=1:bordercolor=black@0.5:shadowx=3:shadowy=3:shadowcolor=black@0.85:box=1:boxcolor=black@0.18:boxborderw=14', 'yellow': 'fontcolor=0xFFE23B:shadowx=3:shadowy=3:shadowcolor=black@0.7',
      'pop': 'fontcolor=white:borderw=6:bordercolor=black@0.85:shadowx=3:shadowy=3', 'box': 'fontcolor=white:box=1:boxcolor=black@0.55:boxborderw=26',
      'neon': 'fontcolor=$c:borderw=4:bordercolor=white:shadowx=2:shadowy=2:shadowcolor=black', 'gold': 'fontcolor=$c:borderw=6:bordercolor=black'}[r.capStyle] ?? 'fontcolor=white';
    final pos = s?.pos ?? ((s != null && s.capBottom) ? 'low' : r.capPos);
    final base = pos == 'top' ? 'h*0.12' : pos == 'low' ? 'h*0.70' : '(h-text_h)/2';
    final y = lv == 0 ? "'($base)+40*max(0,1-(t-$a)/0.3)'" : "'$base'"; final al = lv == 0 ? ":alpha='min(1,(t-$a)/0.3)'" : '';
    return "drawtext=fontfile=$fontPath:textfile=$tf:fontsize=$sz:line_spacing=10:$st:x=(w-text_w)/2:y=$y$al:enable='between(t,$a,$b)'${lv == 0 ? ':text_align=C' : ''}";
  }
  static Future<String> _run(Reel r, int lv) async {
    final dir = await getTemporaryDirectory(); final fp = await font(r.capStyle == 'yellow' ? 'sans' : r.font);
    final args = <String>['-y']; final fc = StringBuffer(); var total = 0.0; final n = r.segs.length; final useOrig = r.orig && lv < 2; final ods = <double>[];
    for (var i = 0; i < n; i++) {
      final s = r.segs[i]; final d = s.dur.clamp(0.4, max(0.4, s.maxDur - s.start)).toDouble(); final od = d / s.speed; total += od; ods.add(od);
      args.addAll(['-ss', '${s.start}', '-t', '$d', '-i', s.path]);
      final p = <String>[];
      if (s.rot == 90) { p.add('transpose=1'); } else if (s.rot == 180) { p.addAll(['transpose=1', 'transpose=1']); } else if (s.rot == 270) { p.add('transpose=2'); }
      p.addAll(['scale=1134:2016:force_original_aspect_ratio=increase', s.fx != null ? "crop=1134:2016:x='min(iw-ow,max(0,${s.fx}*iw-ow/2))':y='(ih-oh)/2'" : 'crop=1134:2016']);
      if (s.reverse) p.add('reverse');
      p.addAll(['setpts=(PTS-STARTPTS)/${s.speed}', 'fps=30']);
      p.add(lv == 0 ? "crop=1080:1920:x='(iw-ow)*${i.isEven ? "min(1,t/$od)" : "max(0,1-t/$od)"}':y='(ih-oh)/2'" : 'crop=1080:1920');
      p.addAll(['setsar=1', grades[s.grade] ?? grades['natural']!]);
      if (lv == 0) { p.add('vignette=PI/8'); if (r.grain) p.add('noise=alls=6:allf=t'); p.add('fade=t=in:st=0:d=0.1'); if (i == n - 1) p.add('fade=t=out:st=${max(0.0, od - 0.3)}:d=0.3'); }
      fc.write('[$i:v]${p.join(",")}[v$i];');
      if (useOrig) {
        s.hasAudio ??= await hasAudio(s.path);
        if (s.hasAudio!) {
          final at = s.speed < 0.5 ? 'atempo=0.5,atempo=${s.speed / 0.5}' : 'atempo=${s.speed}';
          fc.write('[$i:a]aresample=44100,aformat=channel_layouts=stereo,${s.reverse ? "areverse," : ""}$at,asetpts=PTS-STARTPTS,apad,atrim=0:$od[a$i];');
        } else { fc.write('anullsrc=r=44100:cl=stereo,atrim=0:$od,asetpts=PTS-STARTPTS[a$i];'); }
      }
    }
    for (var i = 0; i < n; i++) { fc.write('[v$i]'); if (useOrig) fc.write('[a$i]'); }
    fc.write('concat=n=$n:v=1:a=${useOrig ? 1 : 0}[cat]${useOrig ? "[oa]" : ""}');
    // captions: statement = text parts spread over the whole reel; story = one line per clip
    final wins = <List<Object>>[];
    if (lv < 2) {
      if (r.mode == 'statement') { final k = r.statement.length; for (var i = 0; i < k; i++) { wins.add([r.statement[i], total * i / k, total * (i + 1) / k]); } }
      else { var t0 = 0.0, cs = 0.0; var cur = ''; var ci = 0;
        for (var i = 0; i < n; i++) { final c = r.segs[i].caption.trim(); if (c != cur) { if (cur.isNotEmpty) wins.add([cur, cs, t0, ci]); cur = c; cs = t0; ci = i; } t0 += ods[i]; }
        if (cur.isNotEmpty) wins.add([cur, cs, t0, ci]); }
    }
    var last = 'cat';
    for (var j = 0; j < wins.length; j++) {
      final text = wins[j][0] as String; final sz = text.length <= 30 ? 58 : text.length <= 60 ? 52 : text.length <= 120 ? 46 : 42;
      final tf = File('${dir.path}/cap_$j.txt'); await tf.writeAsString(_wrap(text, sz));
      fc.write(';[$last]${_cap(r, r.mode == 'story' ? r.segs[min(wins[j][3] as int, n - 1)] : null, fp, tf.path, wins[j][1] as double, wins[j][2] as double, sz, lv)}[c$j]'); last = 'c$j';
    }
    fc.write(';[$last]format=yuv420p[out]');
    var idx = n; final mix = <String>[];
    if (useOrig) { fc.write(';[oa]volume=0.7[m0]'); mix.add('[m0]'); }
    if (r.music != null && File(r.music!).existsSync() && lv < 2) {
      args.addAll(['-i', r.music!]);
      fc.write(';[$idx:a]aresample=44100,aformat=channel_layouts=stereo,volume=0.4,afade=t=in:d=0.5,afade=t=out:st=${max(0.5, total - 1)}:d=1[m1]'); mix.add('[m1]'); idx++;
    }
    if (r.voice != null && r.voiceOn && File(r.voice!).existsSync() && lv < 2) {
      args.addAll(['-f', 's16le', '-ar', '24000', '-ac', '1', '-i', r.voice!]);
      fc.write(';[$idx:a]aresample=44100,aformat=channel_layouts=stereo,volume=1.5[m2]'); mix.add('[m2]'); idx++;
    }
    final maps = <String>['-map', '[out]']; const ac = ['-c:a', 'aac', '-b:a', '160k'];
    if (mix.length == 1) { maps.addAll(['-map', mix[0], ...ac]); }
    else if (mix.length > 1) { fc.write(';${mix.join()}amix=inputs=${mix.length}:duration=longest,volume=${mix.length}[mx]'); maps.addAll(['-map', '[mx]', ...ac]); }
    final o = '${dir.path}/aum_${DateTime.now().millisecondsSinceEpoch}.mp4';
    args.addAll(['-filter_complex', fc.toString(), ...maps, '-t', '$total', '-c:v', 'libx264', '-preset', 'ultrafast', '-crf', '21', '-pix_fmt', 'yuv420p', '-movflags', '+faststart', o]);
    final s = await FFmpegKit.executeWithArguments(args);
    if (!ReturnCode.isSuccess(await s.getReturnCode())) throw 'fail';
    return o;
  }
}
