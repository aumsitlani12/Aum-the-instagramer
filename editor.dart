import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:photo_manager_image_provider/photo_manager_image_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:video_player/video_player.dart';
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
  Future<void> _thumb(Seg s) async { final p = await Engine.frame(s.path, s.start, w: 200); if (p != null) { final d = await File(p).readAsBytes(); if (mounted) setState(() => s.thumb = d); } }
  Future<void> save() async {
    if (out == null) return;
    String msg;
    try {
      await PhotoManager.editor.saveVideo(File(out!), title: 'Aum_${DateTime.now().millisecondsSinceEpoch}.mp4', relativePath: 'Movies/Aum');
      msg = 'Saved to your gallery (Movies/Aum)';
    } catch (e) { msg = 'Could not save: $e'; }
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }
  Future<void> render() async {
    setState(() => busy = true);
    try {
      final p = await Engine.render(widget.reel);
      final old = vc; vc = VideoPlayerController.file(File(p)); await vc!.initialize(); await vc!.setLooping(true); await vc!.play(); out = p; old?.dispose();
    } catch (e) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e'))); }
    if (mounted && Engine.level > 0) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(Engine.level == 1 ? 'Rendered in safe mode (simpler effects)' : 'Rendered in basic mode (no captions or sound)')));
    if (mounted) setState(() => busy = false);
  }
  Future<void> replace(Seg s) async {
    final a = await showModalBottomSheet<AssetEntity>(context: context, builder: (c) => GridView.builder(
      padding: const EdgeInsets.all(8), gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 3, mainAxisSpacing: 6, crossAxisSpacing: 6),
      itemCount: widget.assets.length, itemBuilder: (c, i) => GestureDetector(onTap: () => Navigator.pop(c, widget.assets[i]), child: AssetEntityImage(widget.assets[i], isOriginal: false, fit: BoxFit.cover))));
    if (a == null) return; final f = await a.file; if (f == null) return;
    setState(() { s.path = f.path; s.start = 0; s.maxDur = a.duration.toDouble(); s.dur = s.dur.clamp(0.5, a.duration.toDouble()); }); _thumb(s);
  }
  void edit(Seg s, int i) => showModalBottomSheet(context: context, isScrollControlled: true, builder: (c) => StatefulBuilder(builder: (c, set) {
    void u(VoidCallback f) { setState(f); set(() {}); }
    return Padding(padding: EdgeInsets.fromLTRB(16, 16, 16, MediaQuery.of(c).viewInsets.bottom + 16), child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
      TextFormField(initialValue: s.caption, decoration: const InputDecoration(labelText: 'Caption'), onChanged: (v) => s.caption = v),
      Text('Length ${s.dur.toStringAsFixed(1)}s'), Slider(min: 0.5, max: 4.0, value: s.dur.clamp(0.5, 4.0), onChanged: (v) => u(() => s.dur = v)),
      Text('Start ${s.start.toStringAsFixed(1)}s'), Slider(min: 0.0, max: s.maxStart, value: s.start.clamp(0.0, s.maxStart), onChanged: (v) => u(() => s.start = v), onChangeEnd: (v) => _thumb(s)),
      Text('Speed ${s.speed.toStringAsFixed(2)}x'), Slider(min: 0.25, max: 2, value: s.speed, onChanged: (v) => u(() => s.speed = v)),
      SwitchListTile(title: const Text('Reverse'), value: s.reverse, onChanged: (v) => u(() => s.reverse = v)),
      SwitchListTile(title: const Text('Caption at bottom'), value: s.capBottom, onChanged: (v) => u(() => s.capBottom = v)),
      ListTile(leading: const Icon(Icons.rotate_right), title: Text('Rotate 90 (now ${s.rot})'), onTap: () => u(() => s.rot = (s.rot + 90) % 360)),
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
    appBar: AppBar(title: Text(widget.reel.title), actions: [IconButton(icon: const Icon(Icons.download), onPressed: (out == null || busy) ? null : save), IconButton(icon: const Icon(Icons.ios_share), onPressed: out == null ? null : () => Share.shareXFiles([XFile(out!)]))]),
    body: Column(children: [
      Expanded(child: Center(child: busy || vc == null ? const CircularProgressIndicator() : AspectRatio(aspectRatio: 9 / 16, child: VideoPlayer(vc!)))),
      Padding(padding: const EdgeInsets.all(8), child: Text('Style: ${widget.reel.style}. Tap a clip to edit, drag to reorder.')),
      SizedBox(height: 110, child: ReorderableListView(scrollDirection: Axis.horizontal, onReorder: (o, n) { setState(() { if (n > o) n--; segs.insert(n, segs.removeAt(o)); }); render(); }, children: [
        for (var i = 0; i < segs.length; i++) GestureDetector(key: ObjectKey(segs[i]), onTap: () => edit(segs[i], i), child: Container(width: 70, margin: const EdgeInsets.all(4),
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(10), image: segs[i].thumb == null ? null : DecorationImage(image: MemoryImage(segs[i].thumb!), fit: BoxFit.cover)),
          alignment: Alignment.bottomCenter, child: Text('${i + 1}', style: const TextStyle(fontWeight: FontWeight.bold)))),
      ])),
      SizedBox(height: 46, child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 8), children: [
        for (final c in ['soft', 'yellow', 'pop', 'box', 'neon', 'gold']) Padding(padding: const EdgeInsets.only(right: 6), child: ChoiceChip(label: Text('Aa $c'), selected: widget.reel.capStyle == c, onSelected: (_) { setState(() => widget.reel.capStyle = c); render(); })),
        Padding(padding: const EdgeInsets.only(right: 6), child: FilterChip(label: const Text('Original sound'), selected: widget.reel.orig, onSelected: (v) { setState(() => widget.reel.orig = v); render(); })),
        Padding(padding: const EdgeInsets.only(right: 6), child: FilterChip(label: const Text('AI voice'), selected: widget.reel.voice != null && widget.reel.voiceOn, onSelected: widget.reel.voice == null ? null : (v) { setState(() => widget.reel.voiceOn = v); render(); })),
        Padding(padding: const EdgeInsets.only(right: 6), child: FilterChip(label: const Text('Film grain'), selected: widget.reel.grain, onSelected: (v) { setState(() => widget.reel.grain = v); render(); })),
        Padding(padding: const EdgeInsets.only(right: 6), child: ActionChip(avatar: const Icon(Icons.music_note, size: 16), label: Text(widget.reel.music == null ? 'Add music' : 'Remove music'), onPressed: () async {
          if (widget.reel.music != null) { setState(() => widget.reel.music = null); render(); return; }
          final r = await FilePicker.platform.pickFiles(type: FileType.audio);
          if (r != null && r.files.single.path != null) { widget.reel.music = r.files.single.path; render(); } })),
        Padding(padding: const EdgeInsets.only(right: 6), child: ActionChip(avatar: const Icon(Icons.edit, size: 16), label: const Text('Edit text'), onPressed: () {
          if (widget.reel.mode == 'story') { ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Tap a clip to edit its caption'))); return; }
          final ctl = TextEditingController(text: widget.reel.statement.join(' | '));
          showDialog(context: context, builder: (c) => AlertDialog(title: const Text('Reel text (use | to split parts)'), content: TextField(controller: ctl, maxLines: 6),
            actions: [TextButton(onPressed: () { final p = ctl.text.split('|').map((x) => x.trim()).where((x) => x.isNotEmpty).take(3).toList(); if (p.isNotEmpty) widget.reel.statement = p; Navigator.pop(c); render(); }, child: const Text('Apply'))])); })),
        ActionChip(avatar: const Icon(Icons.tag, size: 16), label: const Text('Post kit'), onPressed: () {
          final txt = '${widget.reel.post}\n\n${widget.reel.tags.map((t) => "#$t").join(" ")}${widget.reel.musicIdea.isEmpty ? "" : "\n\nMusic idea: ${widget.reel.musicIdea}"}';
          showDialog(context: context, builder: (c) => AlertDialog(title: const Text('Caption + hashtags'), content: SelectableText(txt), actions: [TextButton(onPressed: () { Clipboard.setData(ClipboardData(text: txt)); Navigator.pop(c); }, child: const Text('Copy'))])); }),
      ])),
      SafeArea(child: Padding(padding: const EdgeInsets.all(8), child: Row(children: [
        Expanded(child: OutlinedButton(onPressed: busy ? null : render, child: const Text('Re-render'))),
        const SizedBox(width: 6), Expanded(child: FilledButton.tonal(onPressed: (out == null || busy) ? null : save, child: const Text('Save'))),
        const SizedBox(width: 6), Expanded(child: FilledButton(onPressed: out == null ? null : () => Share.shareXFiles([XFile(out!)]), child: const Text('Share'))),
      ]))),
    ]));
}
