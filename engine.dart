import 'dart:io';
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
  static Future<String> render(Reel r) async {
    final dir = await getTemporaryDirectory();
    final font = File('${dir.path}/f.ttf');
    if (!font.existsSync()) await font.writeAsBytes((await rootBundle.load('assets/font.ttf')).buffer.asUint8List());
    final args = <String>['-y']; final fc = StringBuffer();
    for (var i = 0; i < r.segs.length; i++) {
      final s = r.segs[i];
      args.addAll(['-ss', '${s.start}', '-t', '${s.dur}', '-i', s.path]);
      final t = s.caption.replaceAll(RegExp(r"[':\\%]"), '');
      final y = s.capBottom ? 'h*0.80' : 'h*0.12';
      final rev = s.reverse ? 'reverse,' : '';
      fc.write('[$i:v]scale=1080:1920:force_original_aspect_ratio=increase,crop=1080:1920,setsar=1,fps=30,${grades[s.grade] ?? grades['punch']},$rev'
          'setpts=(PTS-STARTPTS)/${s.speed},drawtext=fontfile=${font.path}:text=\'$t\':fontsize=68:fontcolor=white:borderw=5:bordercolor=black@0.8:x=(w-text_w)/2:y=$y[v$i];');
    }
    for (var i = 0; i < r.segs.length; i++) fc.write('[v$i]');
    fc.write('concat=n=${r.segs.length}:v=1:a=0[out]');
    final o = '${dir.path}/aum_${DateTime.now().millisecondsSinceEpoch}.mp4';
    args.addAll(['-filter_complex', fc.toString(), '-map', '[out]', '-c:v', 'libx264', '-preset', 'veryfast', '-crf', '18', '-pix_fmt', 'yuv420p', '-movflags', '+faststart', o]);
    final s = await FFmpegKit.executeWithArguments(args);
    if (!ReturnCode.isSuccess(await s.getReturnCode())) throw 'Render failed. Try replacing the last clip you changed.';
    return o;
  }
}
