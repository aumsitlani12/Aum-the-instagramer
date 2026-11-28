import 'dart:io';
import 'dart:math';
import 'package:ffmpeg_kit_flutter_new/ffmpeg_kit.dart';
import 'package:path_provider/path_provider.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';
import 'engine.dart';
class Gallery {
  final _fd = FaceDetector(options: FaceDetectorOptions(performanceMode: FaceDetectorMode.fast, enableClassification: true));
  static final _skip = RegExp(r'screen|record|download|movie|status|telegram|snap|save', caseSensitive: false);
  Future<List<AssetPathEntity>> albums() async {
    final ps = await PhotoManager.requestPermissionExtend();
    if (!ps.hasAccess) throw 'Please allow gallery access';
    return PhotoManager.getAssetPathList(type: RequestType.video);
  }
  Future<List<AssetEntity>> videos({Set<String>? ids}) async {
    final all = await albums();
    var use = (ids != null && ids.isNotEmpty) ? all.where((p) => ids.contains(p.id)).toList() : all.where((p) => !p.isAll && !_skip.hasMatch(p.name)).toList();
    if (use.isEmpty) use = all.where((p) => p.isAll).toList();
    final out = <AssetEntity>[]; final seen = <String>{};
    for (final p in use) { for (final a in await p.getAssetListPaged(page: 0, size: 80)) { if (a.duration >= 2 && seen.add(a.id)) out.add(a); } }
    if (out.isEmpty) throw 'No videos found in the chosen source';
    return out;
  }
  // v1: keeps clips where a face is clearly visible (plug MobileFaceNet in later for "only me")
  Future<List<AssetEntity>> withPerson(List<AssetEntity> all) async {
    final out = <AssetEntity>[];
    for (final a in all) {
      try {
        final f = await a.file; if (f == null) continue;
        final t = await Engine.frame(f.path, a.duration / 2.0, w: 720);
        if (t == null) continue;
        final faces = await _fd.processImage(InputImage.fromFilePath(t));
        if (faces.any((x) => x.boundingBox.height > 110)) out.add(a);
      } catch (_) {}
    }
    return out;
  }
  // Best moments of a long video: samples frames, scores faces (size + smile), returns start times 6s+ apart.
  Future<List<double>> moments(AssetEntity a, {int k = 2}) async {
    try {
      final f = await a.file; if (f == null) return [0.0];
      final dir = (await getTemporaryDirectory()).path; final base = '$dir/mm_${a.id.hashCode}';
      final rate = (40 / a.duration).clamp(0.05, 0.5).toDouble();
      await FFmpegKit.executeWithArguments(['-y', '-i', f.path, '-vf', 'fps=$rate,scale=360:-2', '-frames:v', '40', '-q:v', '5', '${base}_%03d.jpg']);
      final sc = <MapEntry<double, double>>[];
      for (var i = 1; i <= 40; i++) {
        final p = '${base}_${i.toString().padLeft(3, '0')}.jpg'; if (!File(p).existsSync()) break;
        try {
          final faces = await _fd.processImage(InputImage.fromFilePath(p)); double s = 0;
          for (final x in faces) { s = max(s, x.boundingBox.height + (x.smilingProbability ?? 0) * 80); }
          sc.add(MapEntry((i - 1) / rate, s));
        } catch (_) {}
        try { File(p).deleteSync(); } catch (_) {}
      }
      sc.sort((x, y) => y.value.compareTo(x.value));
      final out = <double>[];
      for (final e in sc) { if (out.every((t) => (t - e.key).abs() >= 6)) out.add(e.key); if (out.length >= k) break; }
      return out.isEmpty ? [0.0] : out.map((t) => max(0.0, t - 0.5)).toList();
    } catch (_) { return [0.0]; }
  }
}
