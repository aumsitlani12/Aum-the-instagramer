import 'dart:io';
import 'dart:ui' as ui;
import 'dart:math';
import 'package:photo_manager/photo_manager.dart';
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';
import 'engine.dart';
class Gallery {
  static String dbg = '';
  final _fd = FaceDetector(options: FaceDetectorOptions(performanceMode: FaceDetectorMode.fast, enableClassification: true));
  static final _skip = RegExp(r'screen|record|download|movie|status|telegram|snap|save|\baum\b', caseSensitive: false);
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
    for (final p in use) {
      final total = await p.assetCountAsync;
      for (var pg = 0; pg * 100 < total; pg++) { for (final a in await p.getAssetListPaged(page: pg, size: 100)) { if (a.duration >= 2 && seen.add(a.id)) out.add(a); } }
    }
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
  // Face center (x, y as 0..1 of the frame) of the largest face at time t, or null.
  Future<List<double>?> faceAt(String path, double t) async {
    try {
      final p = await Engine.frame(path, t, w: 360); if (p == null) { dbg = 'no frame'; return null; }
      final codec = await ui.instantiateImageCodec(await File(p).readAsBytes()); final im = (await codec.getNextFrame()).image;
      final w = im.width.toDouble(), h = im.height.toDouble(); im.dispose();
      final faces = await _fd.processImage(InputImage.fromFilePath(p)); if (faces.isEmpty) { dbg = 'no face seen'; return null; }
      var big = faces.first; for (final f in faces) { if (f.boundingBox.height > big.boundingBox.height) big = f; }
      final c = big.boundingBox.center; return [(c.dx / w).clamp(0.0, 1.0).toDouble(), (c.dy / h).clamp(0.0, 1.0).toDouble()];
    } catch (e) { dbg = '$e'; return null; }
  }
  // Best moments of a long video: 14 quick seeks (fast), scores faces by size + smile, picks times 6s+ apart.
  Future<List<double>> moments(AssetEntity a, {int k = 2}) async {
    try {
      final f = await a.file; if (f == null) return [0.0];
      const n = 14; final sc = <MapEntry<double, double>>[];
      for (var i = 0; i < n; i++) {
        final t = (i + 0.5) * a.duration / n;
        final p = await Engine.frame(f.path, t, w: 360); if (p == null) continue;
        try {
          final faces = await _fd.processImage(InputImage.fromFilePath(p)); double s = 0;
          for (final x in faces) { s = max(s, x.boundingBox.height + (x.smilingProbability ?? 0) * 80); }
          sc.add(MapEntry(t, s));
        } catch (_) {}
      }
      sc.sort((x, y) => y.value.compareTo(x.value));
      final out = <double>[];
      for (final e in sc) { if (out.every((t) => (t - e.key).abs() >= 6)) out.add(e.key); if (out.length >= k) break; }
      return out.isEmpty ? [0.0] : out.map((t) => max(0.0, t - 0.5)).toList();
    } catch (_) { return [0.0]; }
  }
}
