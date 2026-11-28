import 'dart:io';
import 'dart:math';
import 'package:ffmpeg_kit_flutter_new/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new/return_code.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'models.dart';
class Engine {
  static const grades = {
    'punch': 'eq=contrast=1.15:saturation=1.3,unsharp=5:5:0.6',
    'cinematic': 'curves=preset=cross_process,eq=saturation=1.1',
    'moody': 'eq=contrast=1.2:brightness=-0.04:saturation=0.85',
    'warm': 'colorbalance=rs=0.1:bs=-0.1,eq=saturation=1.2',
  };
  static Future<String?> frame(String path, double t, {int w = 360}) async {
    try {
      final dir = await getTemporaryDirectory();
      final o = '${dir.path}/th_${path.hashCode}_${(t * 10).round()}_$w.jpg';
      final s = await FFmpegKit.executeWithArguments(['-y', '-ss', '$t', '-i', path, '-frames:v', '1', '-vf', 'scale=$w:-2', '-q:v', '4', o]);
      return ReturnCode.isSuccess(await s.getReturnCode()) && File(o).existsSync() ? o : null;
    } catch (_) { return null; }
  }
  static int level = 0; // 0 premium, 1 safe, 2 bare (no captions)
  static Future<String> render(Reel r) async {
    for (var l = 0; l < 3; l++) { try { final p = await _run(r, l); level = l; return p; } catch (_) {} }
    throw 'Could not render. Try replacing the clips.';
  }
  static String _cap(Reel r, Seg s, String font, int lv) {
    final t = s.caption.replaceAll(RegExp(r"[':\\%\n]"), ' ').trim();
    final sz = t.length > 20 ? 54 : t.length > 14 ? 64 : 76; final c = '0x${r.accent}';
    final st = {'pop': 'fontcolor=white:borderw=6:bordercolor=black@0.85:shadowx=3:shadowy=3', 'box': 'fontcolor=white:box=1:boxcolor=black@0.55:boxborderw=26',
      'neon': 'fontcolor=$c:borderw=4:bordercolor=white:shadowx=2:shadowy=2:shadowcolor=black', 'gold': 'fontcolor=$c:borderw=6:bordercolor=black'}[r.capStyle] ?? 'fontcolor=white:borderw=6:bordercolor=black';
    final base = s.capBottom ? 'h*0.78' : 'h*0.14';
    final y = lv == 0 ? "'$base+70*max(0,1-t/0.25)'" : base; final a = lv == 0 ? ":alpha='min(1,t/0.2)'" : '';
    return "drawtext=fontfile=$font:text='$t':fontsize=$sz:$st:x=(w-text_w)/2:y=$y$a";
  }
  static Future<String> _run(Reel r, int lv) async {
    final dir = await getTemporaryDirectory(); final font = File('${dir.path}/f.ttf');
    if (!font.existsSync()) await font.writeAsBytes((await rootBundle.load('assets/font.ttf')).buffer.asUint8List());
    final args = <String>['-y']; final fc = StringBuffer(); var total = 0.0; final n = r.segs.length;
    for (var i = 0; i < n; i++) {
      final s = r.segs[i]; final d = s.dur.clamp(0.4, max(0.4, s.maxDur - s.start)).toDouble(); final od = d / s.speed; total += od;
      args.addAll(['-ss', '${s.start}', '-t', '$d', '-i', s.path]);
      final p = <String>['scale=1188:2112:force_original_aspect_ratio=increase', 'crop=1188:2112'];
      if (s.reverse) p.add('reverse');
      p.addAll(['setpts=(PTS-STARTPTS)/${s.speed}', 'fps=30']);
      p.add(lv == 0 ? "crop=1080:1920:x='(iw-ow)*${i.isEven ? "min(1,t/$od)" : "max(0,1-t/$od)"}':y='(ih-oh)/2'" : 'crop=1080:1920');
      p.addAll(['setsar=1', grades[s.grade] ?? grades['punch']!]);
      if (lv == 0) { p.add('vignette=PI/6'); if (r.grain) p.add('noise=alls=6:allf=t'); p.add('fade=t=in:st=0:d=0.1'); if (i == n - 1) p.add('fade=t=out:st=${max(0.0, od - 0.3)}:d=0.3'); }
      if (lv < 2 && s.caption.trim().isNotEmpty) p.add(_cap(r, s, font.path, lv));
      fc.write('[$i:v]${p.join(",")}[v$i];');
    }
    for (var i = 0; i < n; i++) fc.write('[v$i]');
    fc.write('concat=n=$n:v=1:a=0[out]');
    final maps = <String>['-map', '[out]'];
    if (r.music != null && File(r.music!).existsSync() && lv < 2) {
      args.addAll(['-i', r.music!]);
      fc.write(';[$n:a]afade=t=in:d=0.5,afade=t=out:st=${max(0.5, total - 1)}:d=1[a]');
      maps.addAll(['-map', '[a]', '-c:a', 'aac', '-b:a', '160k']);
    }
    final o = '${dir.path}/aum_${DateTime.now().millisecondsSinceEpoch}.mp4';
    args.addAll(['-filter_complex', fc.toString(), ...maps, '-t', '$total', '-c:v', 'libx264', '-preset', 'veryfast', '-crf', '19', '-pix_fmt', 'yuv420p', '-movflags', '+faststart', o]);
    final s = await FFmpegKit.executeWithArguments(args);
    if (!ReturnCode.isSuccess(await s.getReturnCode())) throw 'fail';
    return o;
  }
}
