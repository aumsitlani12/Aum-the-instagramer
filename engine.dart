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
  static const _fb = 'https://github.com/google/fonts/raw/main/ofl/';
  static const fonts = {
    'poppins-medium': ['Poppins Medium', 'poppins/Poppins-Medium.ttf'], 'poppins-regular': ['Poppins', 'poppins/Poppins-Regular.ttf'], 'poppins-semibold': ['Poppins Semibold', 'poppins/Poppins-SemiBold.ttf'],
    'poppins-bold': ['Poppins Bold', 'poppins/Poppins-Bold.ttf'], 'montserrat': ['Montserrat', 'montserrat/Montserrat%5Bwght%5D.ttf'], 'inter': ['Inter', 'inter/Inter%5Bopsz%2Cwght%5D.ttf'],
    'roboto': ['Roboto', 'roboto/Roboto%5Bwdth%2Cwght%5D.ttf'], 'dmsans': ['DM Sans', 'dmsans/DMSans%5Bopsz%2Cwght%5D.ttf'], 'playfair': ['Playfair (serif)', 'playfairdisplay/PlayfairDisplay%5Bwght%5D.ttf'],
    'bebas': ['Bebas Neue', 'bebasneue/BebasNeue-Regular.ttf'], 'anton': ['Anton', 'anton/Anton-Regular.ttf'], 'oswald': ['Oswald', 'oswald/Oswald%5Bwght%5D.ttf'],
    'caveat': ['Caveat (hand)', 'caveat/Caveat%5Bwght%5D.ttf'], 'pacifico': ['Pacifico', 'pacifico/Pacifico-Regular.ttf'], 'lobster': ['Lobster', 'lobster/Lobster-Regular.ttf'],
  };
  static Future<String> font(String id) async {
    final dir = await getTemporaryDirectory(); final base = File('${dir.path}/f.ttf');
    if (!base.existsSync()) await base.writeAsBytes((await rootBundle.load('assets/font.ttf')).buffer.asUint8List());
    final e = fonts[id]; if (e == null) return base.path;
    final f = File('${(await getApplicationDocumentsDirectory()).path}/font_$id.ttf');
    if (f.existsSync() && f.lengthSync() > 20000) return f.path;
    try {
      final r = await http.get(Uri.parse('$_fb${e[1]}')).timeout(const Duration(seconds: 20));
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
  static Future<String> render(Reel r, {bool preview = false, bool fast = false}) async {
    for (var l = 0; l < 3; l++) { try { final p = await _run(r, l, preview, fast); level = l; return p; } catch (_) {} }
    throw 'Could not render. Try replacing the clips.';
  }
  static String wrap(String t, int sz, double wf) {
    final cpl = max(8, (wf * 1080 / (sz * 0.55)).floor()); final lines = <String>[]; var cur = '';
    for (final w in t.trim().split(RegExp(r'\s+'))) { if (cur.isEmpty) { cur = w; } else if (cur.length + 1 + w.length <= cpl) { cur += ' $w'; } else { lines.add(cur); cur = w; } }
    if (cur.isNotEmpty) lines.add(cur); return lines.join('\n');
  }
  static double segLen(Seg s) => s.dur.clamp(0.15, max(0.15, s.maxDur - s.start)).toDouble() / s.speed;
  // Caption windows on the reel timeline: [text, start, end, first clip index]
  static List<List<Object>> windows(Reel r) {
    final w = <List<Object>>[]; final ods = [for (final s in r.segs) segLen(s)]; final total = ods.fold<double>(0.0, (a, b) => a + b);
    if (r.mode == 'statement') { final k = r.statement.length; for (var i = 0; i < k; i++) { if (r.statement[i].trim().isNotEmpty) w.add([r.statement[i], total * i / k, total * (i + 1) / k, 0]); } return w; }
    var t0 = 0.0, cs = 0.0; var cur = '', ck = ''; var ci = 0;
    for (var i = 0; i < r.segs.length; i++) {
      final s = r.segs[i]; final c = s.caption.trim(); final key = '$c|${s.tx}|${s.ty}|${s.tsize}|${s.tcolor}|${s.pos}';
      if (key != ck) { if (cur.isNotEmpty) w.add([cur, cs, t0, ci]); cur = c; ck = key; cs = t0; ci = i; } t0 += ods[i];
    }
    if (cur.isNotEmpty) w.add([cur, cs, t0, ci]); return w;
  }
  static String _cap(Reel r, Seg? s, String fp, String tf, double a, double b, int lv, double k) {
    final ts = s?.tsize ?? r.tsize; final sz = max(8, (ts * k).round()); final o = <String>['fontcolor=0x${s?.tcolor ?? r.tcolor}'];
    if (r.tshadow) o.add('shadowx=${max(1, (2 * k).round())}:shadowy=${max(1, (2 * k).round())}:shadowcolor=black@0.6');
    if (r.toutline) o.add('borderw=${max(1, (ts / 14 * k).round())}:bordercolor=black@0.85');
    if (r.tbox) o.add('box=1:boxcolor=black@0.45:boxborderw=${(ts * 0.35 * k).round()}');
    final ty = s?.pos == 'low' ? 0.76 : s?.pos == 'top' ? 0.2 : (s?.ty ?? r.ty ?? (r.capPos == 'low' ? 0.76 : r.capPos == 'top' ? 0.2 : 0.5)); final tx = s?.tx ?? r.tx ?? 0.5;
    final ls = ((s?.tls ?? r.tls ?? -0.2 * ts) * k).round(); final mv = (40 * k).round(); final fade = lv == 0 && r.tanim != 'none'; final slide = lv == 0 && r.tanim == 'slide';
    final x = "'max(20,min(w-text_w-20,w*$tx-text_w/2))'";
    final y = slide ? "'max(20,min(h-text_h-20,h*$ty-text_h/2+$mv*max(0,1-(t-$a)/0.3)))'" : "'max(20,min(h-text_h-20,h*$ty-text_h/2))'";
    final al = fade ? ":alpha='min(1,(t-$a)/0.3)'" : '';
    return "drawtext=fontfile=$fp:textfile=$tf:fontsize=$sz:line_spacing=$ls:${o.join(':')}:x=$x:y=$y$al:enable='between(t,$a,$b)'${lv == 0 ? ':text_align=C' : ''}";
  }
  static Future<String> _run(Reel r, int lv, bool preview, [bool fast = false]) async {
    final dir = await getTemporaryDirectory(); final fp = await font(r.tfont); final k = preview ? 0.5 : (fast ? 2 / 3 : 1.0); final ow = preview ? 540 : (fast ? 720 : 1080), oh = preview ? 960 : (fast ? 1280 : 1920); final exact = r.style == 'cloned look';
    final args = <String>['-y']; final fc = StringBuffer(); var total = 0.0; final n = r.segs.length; final useOrig = r.orig && lv < 2; final ods = <double>[];
    for (var i = 0; i < n; i++) {
      final s = r.segs[i]; final d = s.dur.clamp(0.15, max(0.15, s.maxDur - s.start)).toDouble(); final od = d / s.speed; total += od; ods.add(od);
      args.addAll(['-ss', '${s.start}', '-t', '$d', '-i', s.path]);
      final p = <String>[];
      if (s.rot == 90) { p.add('transpose=1'); } else if (s.rot == 180) { p.addAll(['transpose=1', 'transpose=1']); } else if (s.rot == 270) { p.add('transpose=2'); }
      final zf = s.zoom < 1 ? 1.0 : s.zoom; int ev(double v) => (v / 2).round() * 2; final bw = ev(1134 * k), bh = ev(2016 * k);
      p.addAll(['scale=${ev(1134 * k * zf)}:${ev(2016 * k * zf)}:force_original_aspect_ratio=increase', s.fx != null ? "crop=$bw:$bh:x='min(iw-ow,max(0,${s.fx}*iw-ow/2))':y='(ih-oh)/2'" : 'crop=$bw:$bh']);
      if (s.reverse) p.add('reverse');
      p.addAll(['setpts=(PTS-STARTPTS)/${s.speed}', 'fps=30']);
      p.add(lv == 0 && !exact ? "crop=$ow:$oh:x='(iw-ow)*${i.isEven ? "min(1,t/$od)" : "max(0,1-t/$od)"}':y='(ih-oh)/2'" : 'crop=$ow:$oh');
      if (s.flip) p.add('hflip');
      p.add('setsar=1'); if (!(exact && s.grade == 'natural')) p.add(grades[s.grade] ?? grades['natural']!);
      if (s.bri != 0 || s.con != 1 || s.sat != 1) p.add('eq=brightness=${s.bri}:contrast=${s.con}:saturation=${s.sat}');
      if (lv == 0) { if (!exact) p.add('vignette=PI/8'); if (r.grain) p.add('noise=alls=6:allf=t'); p.add('fade=t=in:st=0:d=0.1'); if (i == n - 1) p.add('fade=t=out:st=${max(0.0, od - 0.3)}:d=0.3'); }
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
    final wins = lv < 2 ? windows(r) : <List<Object>>[];
    var last = 'cat';
    for (var j = 0; j < wins.length; j++) {
      var text = wins[j][0] as String; if (r.tupper) text = text.toUpperCase();
      final sg = r.mode == 'story' ? r.segs[min(wins[j][3] as int, n - 1)] : null;
      final tf = File('${dir.path}/cap_$j.txt'); await tf.writeAsString(wrap(text, (sg?.tsize ?? r.tsize).round(), sg?.twidth ?? r.twidth));
      fc.write(';[$last]${_cap(r, sg, fp, tf.path, wins[j][1] as double, wins[j][2] as double, lv, k)}[c$j]'); last = 'c$j';
    }
    fc.write(';[$last]format=yuv420p[out]');
    var idx = n; final mix = <String>[];
    if (useOrig) { fc.write(';[oa]volume=${r.origVol}[m0]'); mix.add('[m0]'); }
    if (r.music != null && File(r.music!).existsSync() && lv < 2) {
      args.addAll(['-i', r.music!]);
      fc.write(';[$idx:a]aresample=44100,aformat=channel_layouts=stereo,volume=${r.musicVol},afade=t=in:d=0.5,afade=t=out:st=${max(0.5, total - 1)}:d=1[m1]'); mix.add('[m1]'); idx++;
    }
    if (r.voice != null && r.voiceOn && File(r.voice!).existsSync() && lv < 2) {
      args.addAll(['-f', 's16le', '-ar', '24000', '-ac', '1', '-i', r.voice!]);
      fc.write(';[$idx:a]aresample=44100,aformat=channel_layouts=stereo,volume=1.5[m2]'); mix.add('[m2]'); idx++;
    }
    final maps = <String>['-map', '[out]']; const ac = ['-c:a', 'aac', '-b:a', '160k'];
    if (mix.length == 1) { maps.addAll(['-map', mix[0], ...ac]); }
    else if (mix.length > 1) { fc.write(';${mix.join()}amix=inputs=${mix.length}:duration=longest,volume=${mix.length}[mx]'); maps.addAll(['-map', '[mx]', ...ac]); }
    final o = '${dir.path}/aum_${preview ? "p" : "f"}_${DateTime.now().millisecondsSinceEpoch}.mp4';
    args.addAll(['-filter_complex', fc.toString(), ...maps, '-t', '$total', '-c:v', 'libx264', '-preset', 'ultrafast', '-crf', preview ? '28' : '21', '-pix_fmt', 'yuv420p', '-movflags', '+faststart', o]);
    final s = await FFmpegKit.executeWithArguments(args);
    if (!ReturnCode.isSuccess(await s.getReturnCode())) throw 'fail';
    return o;
  }
}
