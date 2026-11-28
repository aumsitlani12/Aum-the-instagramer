import 'dart:io';
import 'dart:math';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:photo_manager_image_provider/photo_manager_image_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:video_player/video_player.dart';
import 'engine.dart';
import 'gallery.dart';
import 'models.dart';
import 'store.dart';
class Editor extends StatefulWidget {
  final Reel reel; final List<AssetEntity> assets;
  const Editor(this.reel, this.assets, {super.key});
  @override State<Editor> createState() => _E();
}
class _E extends State<Editor> {
  VideoPlayerController? vc; String? out; bool busy = false; List<AssetEntity> assets = [];
  Reel get r => widget.reel; List<Seg> get segs => r.segs;
  static const swatches = ['FFFFFF', '000000', 'FFE23B', 'FF4D4D', '4DD2FF', 'FF7AC8', '7CFF8A', 'FF9F40'];
  @override void initState() { super.initState(); assets = widget.assets; for (final s in segs) { _thumb(s); } WidgetsBinding.instance.addPostFrameCallback((_) => render()); }
  @override void dispose() { vc?.dispose(); Store.save(r); super.dispose(); }
  void toast(String m) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m))); }
  Future<void> _thumb(Seg s) async { final p = await Engine.frame(s.path, s.start, w: 200); if (p != null) { final d = await File(p).readAsBytes(); if (mounted) setState(() => s.thumb = d); } }
  Future<void> render() async {
    setState(() => busy = true);
    try {
      final p = await Engine.render(r);
      final old = vc; vc = VideoPlayerController.file(File(p)); await vc!.initialize(); await vc!.setLooping(true); await vc!.play(); out = p; old?.dispose();
      if (Engine.level > 0) toast(Engine.level == 1 ? 'Rendered in safe mode (simpler effects)' : 'Rendered in basic mode (no captions or sound)');
    } catch (e) { toast('$e'); }
    if (mounted) setState(() => busy = false);
    Store.save(r);
  }
  Future<void> save() async {
    if (out == null) return;
    String msg;
    try { await PhotoManager.editor.saveVideo(File(out!), title: 'Aum_${DateTime.now().millisecondsSinceEpoch}.mp4', relativePath: 'Movies/Aum'); r.exported = out; Store.save(r); msg = 'Saved to your gallery (Movies/Aum)'; }
    catch (e) { msg = 'Could not save: $e'; }
    toast(msg);
  }
  Future<AssetEntity?> pick() async {
    if (assets.isEmpty) { try { final p = await SharedPreferences.getInstance(); assets = await Gallery().videos(ids: (p.getStringList('albums') ?? []).toSet()); } catch (e) { toast('$e'); return null; } }
    if (!mounted) return null;
    return showModalBottomSheet<AssetEntity>(context: context, builder: (c) => GridView.builder(padding: const EdgeInsets.all(8),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 3, mainAxisSpacing: 6, crossAxisSpacing: 6), itemCount: assets.length,
      itemBuilder: (c, i) => GestureDetector(onTap: () => Navigator.pop(c, assets[i]), child: AssetEntityImage(assets[i], isOriginal: false, fit: BoxFit.cover))));
  }
  Future<void> replace(Seg s) async {
    final a = await pick(); if (a == null) return; final f = await a.file; if (f == null) return;
    setState(() { s.path = f.path; s.start = 0; s.maxDur = a.duration.toDouble(); s.dur = min(s.dur, a.duration.toDouble()); s.fx = null; }); _thumb(s); render();
  }
  Future<void> addClip() async {
    final a = await pick(); if (a == null) return; final f = await a.file; if (f == null) return;
    final s = Seg(f.path, grade: segs.isEmpty ? 'natural' : segs.last.grade, dur: min(2.0, a.duration.toDouble()), maxDur: a.duration.toDouble());
    setState(() => segs.add(s)); _thumb(s); render();
  }
  Widget sl(String label, double v, double lo, double hi, void Function(double) chg, {void Function(double)? end}) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
    Text('$label  ${v.toStringAsFixed(2)}'), Slider(min: lo, max: hi, value: v.clamp(lo, hi).toDouble(), onChanged: chg, onChangeEnd: end)]);
  void edit(Seg s, int i) => showModalBottomSheet(context: context, isScrollControlled: true, builder: (c) => StatefulBuilder(builder: (c, set) {
    void u(VoidCallback f) { setState(f); set(() {}); }
    return Padding(padding: EdgeInsets.fromLTRB(16, 16, 16, MediaQuery.of(c).viewInsets.bottom + 16), child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
      Text('Clip ${i + 1}', style: const TextStyle(fontWeight: FontWeight.bold)),
      if (r.mode == 'story') TextFormField(initialValue: s.caption, decoration: const InputDecoration(labelText: 'Caption for this clip'), onChanged: (v) => s.caption = v),
      sl('Length (s)', s.dur, 0.3, 8.0, (v) => u(() => s.dur = v)),
      sl('Start (s)', s.start, 0.0, s.maxStart, (v) => u(() => s.start = v), end: (v) => _thumb(s)),
      sl('Speed', s.speed, 0.25, 2.0, (v) => u(() => s.speed = v)),
      sl('Brightness', s.bri, -0.3, 0.3, (v) => u(() => s.bri = v)), sl('Contrast', s.con, 0.7, 1.5, (v) => u(() => s.con = v)),
      sl('Saturation', s.sat, 0.0, 2.0, (v) => u(() => s.sat = v)), sl('Zoom', s.zoom, 1.0, 1.6, (v) => u(() => s.zoom = v)),
      SwitchListTile(title: const Text('Reverse'), value: s.reverse, onChanged: (v) => u(() => s.reverse = v)),
      SwitchListTile(title: const Text('Mirror (flip)'), value: s.flip, onChanged: (v) => u(() => s.flip = v)),
      ListTile(leading: const Icon(Icons.rotate_right), title: Text('Rotate 90 (now ${s.rot})'), onTap: () => u(() => s.rot = (s.rot + 90) % 360)),
      Wrap(spacing: 8, children: [for (final g in Engine.grades.keys) ChoiceChip(label: Text(g), selected: s.grade == g, onSelected: (_) => u(() => s.grade = g))]),
      Wrap(children: [
        TextButton.icon(onPressed: () { Navigator.pop(c); replace(s); }, icon: const Icon(Icons.swap_horiz), label: const Text('Replace')),
        TextButton.icon(onPressed: () { Navigator.pop(c); setState(() => segs.insert(i, s.copy())); render(); }, icon: const Icon(Icons.copy), label: const Text('Duplicate')),
        TextButton.icon(onPressed: () { if (segs.length > 1) { Navigator.pop(c); setState(() => segs.removeAt(i)); render(); } }, icon: const Icon(Icons.delete), label: const Text('Delete')),
      ]),
      FilledButton(onPressed: () { Navigator.pop(c); render(); }, child: const Text('Apply and preview')),
    ])));
  }));
  void textSheet() => showModalBottomSheet(context: context, isScrollControlled: true, builder: (c) => StatefulBuilder(builder: (c, set) {
    void u(VoidCallback f) { setState(f); set(() {}); }
    final runs = <List<Seg>>[];
    if (r.mode == 'story') { for (final s in segs) { if (runs.isNotEmpty && runs.last.first.caption == s.caption) { runs.last.add(s); } else { runs.add([s]); } } }
    return Padding(padding: EdgeInsets.fromLTRB(16, 16, 16, MediaQuery.of(c).viewInsets.bottom + 16), child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
      const Text('Text', style: TextStyle(fontWeight: FontWeight.bold)),
      if (r.mode == 'statement') TextFormField(initialValue: r.statement.join(' | '), maxLines: 4, decoration: const InputDecoration(labelText: 'Text (use | to split into parts)'),
        onChanged: (v) { final p = v.split('|').map((x) => x.trim()).where((x) => x.isNotEmpty).take(6).toList(); if (p.isNotEmpty) r.statement = p; }),
      for (final run in runs) TextFormField(initialValue: run.first.caption, decoration: InputDecoration(labelText: 'Caption (clips ${segs.indexOf(run.first) + 1}-${segs.indexOf(run.last) + 1})'), onChanged: (v) { for (final s in run) { s.caption = v; } }),
      const SizedBox(height: 8), const Text('Font'),
      Wrap(spacing: 6, children: [for (final k in Engine.fonts.keys) ChoiceChip(label: Text(Engine.fonts[k]![0]), selected: r.tfont == k, onSelected: (_) => u(() => r.tfont = k))]),
      sl('Size', r.tsize, 20, 120, (v) => u(() => r.tsize = v)),
      const Text('Color'),
      Wrap(spacing: 8, children: [for (final h in swatches) GestureDetector(onTap: () => u(() => r.tcolor = h), child: Container(width: 34, height: 34,
        decoration: BoxDecoration(color: Color(int.parse('FF$h', radix: 16)), shape: BoxShape.circle, border: Border.all(color: r.tcolor == h ? Colors.pinkAccent : Colors.white24, width: 3))))]),
      TextFormField(key: ValueKey(r.tcolor), initialValue: r.tcolor, decoration: const InputDecoration(labelText: 'Hex color, e.g. FFE23B'), onChanged: (v) { if (RegExp(r'^[0-9a-fA-F]{6}$').hasMatch(v)) r.tcolor = v.toUpperCase(); }),
      sl('Position X', r.tx ?? 0.5, 0.1, 0.9, (v) => u(() { r.tx = v; for (final s in segs) { s.pos = null; } })),
      sl('Position Y', r.ty ?? (r.capPos == 'low' ? 0.76 : r.capPos == 'top' ? 0.2 : 0.5), 0.05, 0.95, (v) => u(() { r.ty = v; for (final s in segs) { s.pos = null; } })),
      sl('Text width', r.twidth, 0.3, 0.95, (v) => u(() => r.twidth = v)),
      SwitchListTile(title: const Text('Shadow'), value: r.tshadow, onChanged: (v) => u(() => r.tshadow = v)),
      SwitchListTile(title: const Text('Outline'), value: r.toutline, onChanged: (v) => u(() => r.toutline = v)),
      SwitchListTile(title: const Text('Background box'), value: r.tbox, onChanged: (v) => u(() => r.tbox = v)),
      SwitchListTile(title: const Text('UPPERCASE'), value: r.tupper, onChanged: (v) => u(() => r.tupper = v)),
      SizedBox(width: double.infinity, child: FilledButton(onPressed: () { Navigator.pop(c); render(); }, child: const Text('Apply and preview'))),
    ])));
  }));
  Widget chip(Widget w) => Padding(padding: const EdgeInsets.only(right: 6), child: w);
  @override Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(r.title, overflow: TextOverflow.ellipsis), actions: [
      IconButton(icon: const Icon(Icons.download), onPressed: (out == null || busy) ? null : save),
      IconButton(icon: const Icon(Icons.ios_share), onPressed: out == null ? null : () => Share.shareXFiles([XFile(out!)]))]),
    body: Column(children: [
      Expanded(child: Center(child: busy || vc == null ? const CircularProgressIndicator() : AspectRatio(aspectRatio: 9 / 16, child: VideoPlayer(vc!)))),
      Padding(padding: const EdgeInsets.all(6), child: Text('${segs.length} clips. Tap a clip to edit, drag to reorder. Draft saved automatically.', style: const TextStyle(fontSize: 12))),
      SizedBox(height: 104, child: ReorderableListView(scrollDirection: Axis.horizontal, onReorder: (o, n) { setState(() { if (n > o) n--; segs.insert(n, segs.removeAt(o)); }); render(); }, children: [
        for (var i = 0; i < segs.length; i++) GestureDetector(key: ObjectKey(segs[i]), onTap: () => edit(segs[i], i), child: Container(width: 64, margin: const EdgeInsets.all(4),
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(10), image: segs[i].thumb == null ? null : DecorationImage(image: MemoryImage(segs[i].thumb!), fit: BoxFit.cover)),
          alignment: Alignment.bottomCenter, child: Text('${i + 1}', style: const TextStyle(fontWeight: FontWeight.bold)))),
      ])),
      SizedBox(height: 46, child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 8), children: [
        chip(ActionChip(avatar: const Icon(Icons.text_fields, size: 16), label: const Text('Text'), onPressed: textSheet)),
        chip(ActionChip(avatar: const Icon(Icons.add, size: 16), label: const Text('Add clip'), onPressed: addClip)),
        chip(FilterChip(label: const Text('Original sound'), selected: r.orig, onSelected: (v) { setState(() => r.orig = v); render(); })),
        chip(FilterChip(label: const Text('AI voice'), selected: r.voice != null && r.voiceOn, onSelected: r.voice == null ? null : (v) { setState(() => r.voiceOn = v); render(); })),
        chip(FilterChip(label: const Text('Film grain'), selected: r.grain, onSelected: (v) { setState(() => r.grain = v); render(); })),
        chip(ActionChip(avatar: const Icon(Icons.music_note, size: 16), label: Text(r.music == null ? 'Add music' : 'Remove music'), onPressed: () async {
          if (r.music != null) { setState(() => r.music = null); render(); return; }
          final f = await FilePicker.platform.pickFiles(type: FileType.audio);
          if (f != null && f.files.single.path != null) { r.music = f.files.single.path; render(); } })),
        ActionChip(avatar: const Icon(Icons.tag, size: 16), label: const Text('Post kit'), onPressed: () {
          final txt = '${r.post}\n\n${r.tags.map((t) => "#$t").join(" ")}${r.musicIdea.isEmpty ? "" : "\n\nMusic idea: ${r.musicIdea}"}';
          showDialog(context: context, builder: (c) => AlertDialog(title: const Text('Caption + hashtags'), content: SelectableText(txt), actions: [TextButton(onPressed: () { Clipboard.setData(ClipboardData(text: txt)); Navigator.pop(c); }, child: const Text('Copy'))])); }),
      ])),
      SafeArea(child: Padding(padding: const EdgeInsets.all(8), child: Row(children: [
        Expanded(child: OutlinedButton(onPressed: busy ? null : render, child: const Text('Re-render'))), const SizedBox(width: 6),
        Expanded(child: FilledButton.tonal(onPressed: (out == null || busy) ? null : save, child: const Text('Save'))), const SizedBox(width: 6),
        Expanded(child: FilledButton(onPressed: out == null ? null : () => Share.shareXFiles([XFile(out!)]), child: const Text('Share'))),
      ]))),
    ]));
}
