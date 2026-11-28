import 'package:photo_manager/photo_manager.dart';
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';
import 'package:video_thumbnail/video_thumbnail.dart';
class Gallery {
  final _fd = FaceDetector(options: FaceDetectorOptions(performanceMode: FaceDetectorMode.fast));
  Future<List<AssetEntity>> videos() async {
    final ps = await PhotoManager.requestPermissionExtend();
    if (!ps.hasAccess) throw 'Please allow gallery access';
    final paths = await PhotoManager.getAssetPathList(onlyAll: true, type: RequestType.video);
    if (paths.isEmpty) throw 'No videos found';
    final l = await paths.first.getAssetListPaged(page: 0, size: 80);
    return l.where((a) => a.duration >= 2).toList();
  }
  // v1: keeps clips where a face is clearly visible (plug MobileFaceNet in later for "only me")
  Future<List<AssetEntity>> withPerson(List<AssetEntity> all) async {
    final out = <AssetEntity>[];
    for (final a in all) {
      try {
        final f = await a.file; if (f == null) continue;
        final t = await VideoThumbnail.thumbnailFile(video: f.path, imageFormat: ImageFormat.JPEG, timeMs: a.duration * 500, quality: 50);
        if (t == null) continue;
        final faces = await _fd.processImage(InputImage.fromFilePath(t));
        if (faces.any((x) => x.boundingBox.height > 120)) out.add(a);
      } catch (_) {}
    }
    return out;
  }
}
