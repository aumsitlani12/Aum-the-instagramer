import 'dart:io';
import 'package:flutter/material.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:photo_manager_image_provider/photo_manager_image_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:video_player/video_player.dart';
import 'package:video_thumbnail/video_thumbnail.dart';
import 'engine.dart';
import 'models.dart';
class Editor extends StatefulWidget {
  final Reel reel; final List<AssetEntity> assets;
  const Editor(this.reel, this.assets, {super.key});
  @override State<Editor> createState() => _E();
}
class _E extends State<Editor> {
  VideoPlayerController? vc; String? out; bool busy = false;
  List<Seg> get segs => widget.reel.segs;
  @override void initState() { super.initState(); for (final s in segs) _thumb(s); WidgetsBinding.instance.addPostFrameCallback((_) => render()); }
  @override void dispose() { vc?.dispose(); super.dispose(); }
  Future<void> _thumb(Seg s) async { final d = await VideoThumbnail.thumbnailData(video: s.path, imageFormat: ImageFormat.JPEG, timeMs: (s.start * 1000).toInt(), maxWidth: 200, quality: 50); if (mounted) setState(() => s.thumb = d); }
  Future<void> render() async {
    setState(() => busy = true);
    try {
      final p = await Engine.render(widget.reel);
      final old = vc; vc = VideoPlayerController.file(File(p)); await vc!.initialize(); await vc!.setLooping(true); await vc!.play(); out = p; old?.dispose();
    } catch (e) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e'))); }
    if (mounted) setState(() => busy = false);
  }
  Future<void> replace(Seg s) async {
    final a = await showModalBottomSheet<AssetEntity>(context: context, builder: (c) => GridView.builder(
      padding: const EdgeInsets.all(8), gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 3, mainAxisSpacing: 6, crossAxisSpacing: 6),
      itemCount: widget.assets.length, itemBuilder: (c, i) => GestureDetector(onTap: () => Navigator.pop(c, widget.assets[i]), child: AssetEntityImage(widget.assets[i], isOriginal: false, fit: BoxFit.cover))));
    if (a == null) return; final f = await a.file; if (f == null) return;
    setState(() { s.path = f.path; s.start = 0; s.dur = s.dur.clamp(0.5, a.duration.toDouble()); }); _thumb(s);
  }
  void edit(Seg s, int i) => showModalBottomSheet(context: context, isScrollControlled: true, builder: (c) => StatefulBuilder(builder: (c, set) {
    void u(VoidCallback f) { setState(f); set(() {}); }
    return Padding(padding: EdgeInsets.fromLTRB(16, 16, 16, MediaQuery.of(c).viewInsets.bottom + 16), child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
      TextFormField(initialValue: s.caption, decoration: const InputDecoration(labelText: 'Caption'), onChanged: (v) => s.caption = v),
      Text('Length ${s.dur.toStringAsFixed(1)}s'), Slider(min: 0.5, max: 4, value: s.dur.clamp(0.5, 4), onChanged: (v) => u(() => s.dur = v)),
      Text('Start ${s.start.toStringAsFixed(1)}s'), Slider(min: 0, max: 20, value: s.start.clamp(0, 20), onChanged: (v) => u(() => s.start = v)),
      Text('Speed ${s.speed.toStringAsFixed(2)}x'), Slider(min: 0.25, max: 2, value: s.speed, onChanged: (v) => u(() => s.speed = v)),
      SwitchListTile(title: const Text('Reverse'), value: s.reverse, onChanged: (v) => u(() => s.reverse = v)),
      SwitchListTile(title: const Text('Caption at bottom'), value: s.capBottom, onChanged: (v) => u(() => s.capBottom = v)),
      Wrap(spacing: 8, children: [for (final g in Engine.grades.keys) ChoiceChip(label: Text(g), selected: s.grade == g, onSelected: (_) => u(() => s.grade = g))]),
      Row(children: [
        TextButton.icon(onPressed: () { Navigator.pop(c); replace(s); }, icon: const Icon(Icons.swap_horiz), label: const Text('Replace')),
        TextButton.icon(onPressed: () { Navigator.pop(c); setState(() => segs.insert(i, s.copy())); }, icon: const Icon(Icons.copy), label: const Text('Duplicate')),
        TextButton.icon(onPressed: () { if (segs.length > 1) { Navigator.pop(c); setState(() => segs.removeAt(i)); } }, icon: const Icon(Icons.delete), label: const Text('Delete')),
      ]),
      FilledButton(onPressed: () { Navigator.pop(c); render(); }, child: const Text('Apply and preview')),
    ])));
  }));
  @override Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.reel.title), actions: [IconButton(icon: const Icon(Icons.ios_share), onPressed: out == null ? null : () => Share.shareXFiles([XFile(out!)]))]),
    body: Column(children: [
      Expanded(child: Center(child: busy || vc == null ? const CircularProgressIndicator() : AspectRatio(aspectRatio: 9 / 16, child: VideoPlayer(vc!)))),
      Padding(padding: const EdgeInsets.all(8), child: Text('Style: ${widget.reel.style}. Tap a clip to edit, drag to reorder.')),
      SizedBox(height: 110, child: ReorderableListView(scrollDirection: Axis.horizontal, onReorder: (o, n) { setState(() { if (n > o) n--; segs.insert(n, segs.removeAt(o)); }); render(); }, children: [
        for (var i = 0; i < segs.length; i++) GestureDetector(key: ObjectKey(segs[i]), onTap: () => edit(segs[i], i), child: Container(width: 70, margin: const EdgeInsets.all(4),
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(10), image: segs[i].thumb == null ? null : DecorationImage(image: MemoryImage(segs[i].thumb!), fit: BoxFit.cover)),
          alignment: Alignment.bottomCenter, child: Text('${i + 1}', style: const TextStyle(fontWeight: FontWeight.bold)))),
      ])),
      SafeArea(child: Padding(padding: const EdgeInsets.all(8), child: Row(children: [
        Expanded(child: OutlinedButton(onPressed: busy ? null : render, child: const Text('Re-render'))),
        const SizedBox(width: 8), Expanded(child: FilledButton(onPressed: out == null ? null : () => Share.shareXFiles([XFile(out!)]), child: const Text('Share to Instagram'))),
      ]))),
    ]));
}
