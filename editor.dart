import 'dart:async';
import 'dart:convert';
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
// CapCut-style editor: big preview, scrubbable timeline (clips, text, music), context toolbars and panels.
class Editor extends StatefulWidget {
  final Reel reel; final List<AssetEntity> assets;
  const Editor(this.reel, this.assets, {super.key});
  @override State<Editor> createState() => _E();
}
class _E extends State<Editor> {
  VideoPlayerController? vc; bool userScroll = false; List<AssetEntity> assets = [];
  final pool = <String, VideoPlayerController>{}; final pending = <String, Future<VideoPlayerController>>{}; int ai = -1, seekTok = 0; bool playing = false; Timer? clock, saveDeb;
  final sw = Stopwatch(); double base = 0; final tickN = ValueNotifier<double>(0); final fontsReady = <String>{};
  int? sel; String tool = '', ttab = 'text'; int selWin = 0; double cur = 0; final sc = ScrollController(); Timer? deb; final hist = <String>[]; int hp = -1;
  double pxs = 56.0; static const bg = Color(0xFF0F0F14), card = Color(0xFF1B1B22), accent = Color(0xFFFF4D9D);
  static const swatches = ['FFFFFF', '000000', 'FFE23B', 'FBFCD3', 'FF4D4D', '4DD2FF', 'FF7AC8', '7CFF8A', 'FF9F40'];
  Reel get r => widget.reel; List<Seg> get segs => r.segs;
  double get total => segs.fold<double>(0.0, (a, s) => a + Engine.segLen(s));
  List<double> starts() { var t = 0.0; final l = <double>[]; for (final s in segs) { l.add(t); t += Engine.segLen(s); } return l; }
  List<Seg> targets() => sel != null && sel! < segs.length ? [segs[sel!]] : segs;
  @override void initState() { super.initState(); assets = widget.assets; for (final s in segs) { _thumb(s); } snap(); _loadFont(r.tfont); WidgetsBinding.instance.addPostFrameCallback((_) => render()); }
  @override void dispose() { clock?.cancel(); saveDeb?.cancel(); deb?.cancel(); for (final f in pending.values) { f.then((c) => c.dispose(), onError: (_) {}); } sc.dispose(); tickN.dispose(); Store.save(r); super.dispose(); }
  void toast(String m) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m))); }
  Future<void> _thumb(Seg s) async { final p = await Engine.frame(s.path, s.start, w: 200); if (p != null) { final d = await File(p).readAsBytes(); if (mounted) setState(() => s.thumb = d); } }
  void snap() {
    final s = jsonEncode(r.toMap()); if (hp >= 0 && hist[hp] == s) return;
    if (hp < hist.length - 1) hist.removeRange(hp + 1, hist.length);
    hist.add(s); hp = hist.length - 1; if (hist.length > 60) { hist.removeAt(0); hp--; }
  }
  void restore(int to) {
    if (to < 0 || to >= hist.length) return; hp = to; final o = Reel.load(jsonDecode(hist[to]) as Map);
    setState(() { r.copyFrom(o); sel = null; }); for (final s in segs) { _thumb(s); } deb?.cancel(); render();
  }
  void schedule() { snap(); _loadFont(r.tfont); if (mounted) setState(() {}); deb?.cancel(); deb = Timer(const Duration(milliseconds: 100), render); saveDeb?.cancel(); saveDeb = Timer(const Duration(seconds: 2), () => Store.save(r)); }
  // ================= LIVE PREVIEW (no re-rendering: every edit shows instantly) =================
  // Each clip plays in its own video player; filters, zoom, flip and captions are drawn by Flutter on the GPU.
  // FFmpeg is only used when you export. Players are pre-loaded one clip ahead so cuts are seamless.
  String _key(int i) => '${segs[i].path}#${i % 2}';
  Future<VideoPlayerController> _mk(String k, String path) async {
    final c = VideoPlayerController.file(File(path), videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true));
    try { await c.initialize(); await c.setLooping(false); } catch (e) { pending.remove(k); await c.dispose(); rethrow; }
    pool[k] = c; return c;
  }
  Future<VideoPlayerController> _ctl(int i) {
    final k = _key(i); final f = pending[k] ??= _mk(k, segs[i].path);
    if (pending.length > 6) {
      final keep = {k, if (i + 1 < segs.length) _key(i + 1), if (i > 0) _key(i - 1), if (ai >= 0 && ai < segs.length) _key(ai)};
      for (final kk in pending.keys.toList()) { if (pending.length <= 6) break; if (!keep.contains(kk)) { pending.remove(kk)?.then((c) => c.dispose(), onError: (_) {}); pool.remove(kk); } }
    }
    return f;
  }
  int segAt(double t) { final st = starts(); var i = 0; for (var k = 0; k < segs.length; k++) { if (t >= st[k]) i = k; } return i; }
  Future<void> _seek(double t, {bool play = false}) async {
    if (segs.isEmpty || !mounted) return; final tok = ++seekTok;
    t = t.clamp(0.0, max(0.0, total - 0.001)).toDouble(); final st = starts(); final i = segAt(t); final s = segs[i];
    try {
      final c = await _ctl(i); if (tok != seekTok || !mounted) return;
      if (vc != null && vc != c) vc!.pause();
      vc = c; ai = i; cur = t; base = t; sw.reset();
      c.setVolume(r.orig ? r.origVol : 0.0); c.setPlaybackSpeed(s.speed.clamp(0.25, 2.0).toDouble());
      await c.seekTo(Duration(milliseconds: ((s.start + (t - st[i]) * s.speed) * 1000).round()));
      if (tok != seekTok || !mounted) return;
      if (play) { await c.play(); sw.start(); } else { await c.pause(); }
      tickN.value = t; setState(() {}); _preload(i);
    } catch (e) { if (tok == seekTok) toast('Preview problem: $e'); }
  }
  Future<void> _preload(int i) async {
    if (i + 1 >= segs.length) return;
    try { final n = segs[i + 1]; final c = await _ctl(i + 1); c.setVolume(0); c.setPlaybackSpeed(n.speed.clamp(0.25, 2.0).toDouble()); await c.seekTo(Duration(milliseconds: (n.start * 1000).round())); } catch (_) {}
  }
  Future<void> render() => _seek(cur, play: playing);
  void _go() {
    playing = true; clock?.cancel(); _seek(cur >= total - 0.05 ? 0.0 : cur, play: true);
    clock = Timer.periodic(const Duration(milliseconds: 16), (_) {
      if (!mounted || !playing || !sw.isRunning) return; final t = base + sw.elapsedMilliseconds / 1000.0;
      if (t >= total) { _seek(0.0, play: true); return; }
      if (segAt(t) != ai) { _seek(t, play: true); return; }
      cur = t; tickN.value = t; if (sc.hasClients && !userScroll) sc.jumpTo((t * pxs).clamp(0.0, sc.position.maxScrollExtent).toDouble());
    });
    setState(() {});
  }
  void _pause() { playing = false; clock?.cancel(); sw.stop(); vc?.pause(); if (mounted) setState(() {}); }
  Future<void> _loadFont(String id) async {
    if (fontsReady.contains(id)) return;
    try { final bytes = await File(await Engine.font(id)).readAsBytes(); final fl = FontLoader('aum_$id')..addFontFromBytes(Future.value(ByteData.view(bytes.buffer))); await fl.load(); fontsReady.add(id); if (mounted) setState(() {}); } catch (_) {}
  }
  static const _gr = {'natural': [1.05, 1.1, -0.03, 0.0, 0.0], 'punch': [1.15, 1.3, 0.0, 0.0, 0.0], 'cinematic': [1.1, 1.1, 0.0, 0.03, -0.03], 'moody': [1.2, 0.85, -0.04, 0.0, 0.0], 'warm': [1.0, 1.2, 0.0, 0.06, -0.06]};
  List<double> _mat(Seg s) {
    final exact = r.style == 'cloned look'; final g = (exact && s.grade == 'natural') ? const [1.0, 1.0, 0.0, 0.0, 0.0] : (_gr[s.grade] ?? _gr['natural']!);
    final c = g[0] * s.con, sat = g[1] * s.sat, o = (0.5 * (1 - c) + g[2] + s.bri) * 255; const lr = 0.213, lg = 0.715, lb = 0.072;
    return [c * (lr * (1 - sat) + sat), c * lg * (1 - sat), c * lb * (1 - sat), 0, o + g[3] * 255, c * lr * (1 - sat), c * (lg * (1 - sat) + sat), c * lb * (1 - sat), 0, o,
      c * lr * (1 - sat), c * lg * (1 - sat), c * (lb * (1 - sat) + sat), 0, o + g[4] * 255, 0, 0, 0, 1, 0];
  }
  Widget _frame() {
    final c = vc;
    if (c == null || ai < 0 || ai >= segs.length || !c.value.isInitialized) return const ColoredBox(color: Colors.black, child: Center(child: SizedBox(width: 26, height: 26, child: CircularProgressIndicator(strokeWidth: 2))));
    final s = segs[ai]; final sz = c.value.size; final z = max(1.0, s.zoom);
    Widget v = FittedBox(fit: BoxFit.cover, alignment: Alignment(((s.fx ?? 0.5) * 2 - 1).clamp(-1.0, 1.0).toDouble(), 0), clipBehavior: Clip.hardEdge, child: SizedBox(width: sz.width, height: sz.height, child: VideoPlayer(c)));
    if (s.rot != 0) v = RotatedBox(quarterTurns: s.rot ~/ 90, child: v);
    v = Transform(alignment: Alignment.center, transform: Matrix4.diagonal3Values((s.flip ? -1.0 : 1.0) * z, z, 1.0), child: v);
    return ColorFiltered(colorFilter: ColorFilter.matrix(_mat(s)), child: v);
  }
  Widget _capLayer(double t, double w) {
    if (segs.isEmpty) return const SizedBox.shrink();
    final wins = Engine.windows(r); var j = -1; for (var k = 0; k < wins.length; k++) { if (t >= (wins[k][1] as double) && t < (wins[k][2] as double)) j = k; }
    if (j < 0) return const SizedBox.shrink();
    final sg = r.mode == 'story' ? segs[min(wins[j][3] as int, segs.length - 1)] : null; var text = wins[j][0] as String; if (r.tupper) text = text.toUpperCase(); if (text.trim().isEmpty) return const SizedBox.shrink();
    final k = w / 1080, h = w * 16 / 9; final ts = sg?.tsize ?? r.tsize; final bw = (sg?.twidth ?? r.twidth) * w;
    final ty = sg?.pos == 'low' ? 0.76 : sg?.pos == 'top' ? 0.2 : (sg?.ty ?? r.ty ?? (r.capPos == 'low' ? 0.76 : r.capPos == 'top' ? 0.2 : 0.5)); final tx = sg?.tx ?? r.tx ?? 0.5;
    final ls = sg?.tls ?? r.tls ?? -0.2 * ts; final col = Color(int.parse('FF${sg?.tcolor ?? r.tcolor}', radix: 16));
    final st = TextStyle(fontFamily: fontsReady.contains(r.tfont) ? 'aum_${r.tfont}' : null, fontSize: ts * k, color: col, height: ((ts * 1.2 + ls) / ts).clamp(0.6, 2.0).toDouble(), backgroundColor: r.tbox ? const Color(0x73000000) : null,
      shadows: [if (r.tshadow) Shadow(color: const Color(0x99000000), offset: Offset(2 * k, 2 * k)), if (r.toutline) for (final o in const [Offset(-1, -1), Offset(1, -1), Offset(-1, 1), Offset(1, 1)]) Shadow(color: const Color(0xD9000000), offset: o * (ts / 14 * k))]);
    return Stack(children: [Positioned(left: tx * w - bw / 2, width: bw, top: ty * h, child: FractionalTranslation(translation: const Offset(0, -0.5), child: Text(text, textAlign: TextAlign.center, style: st)))]);
  }
  Future<void> export(bool share, {bool fast = false}) async {
    _pause();
    showDialog(context: context, barrierDismissible: false, builder: (c) => const AlertDialog(content: Row(children: [CircularProgressIndicator(), SizedBox(width: 16), Expanded(child: Text('Exporting your reel in full quality...'))])));
    String? p; try { p = await Engine.render(r, fast: fast); } catch (e) { toast('$e'); }
    if (mounted) Navigator.of(context, rootNavigator: true).pop();
    if (p == null) return;
    if (share) { r.exported = p; Store.save(r); await Share.shareXFiles([XFile(p)]); return; }
    try { await PhotoManager.editor.saveVideo(File(p), title: 'Aum_${DateTime.now().millisecondsSinceEpoch}.mp4', relativePath: 'Movies/Aum'); r.exported = p; Store.save(r); toast('Saved to your gallery (Movies/Aum)'); }
    catch (e) { toast('Could not save: $e'); }
  }
  void exportSheet() => showModalBottomSheet(context: context, builder: (c) => SafeArea(child: Column(mainAxisSize: MainAxisSize.min, children: [
    const ListTile(title: Text('Export in full quality (1080x1920)', style: TextStyle(fontWeight: FontWeight.bold))),
    ListTile(leading: const Icon(Icons.download), title: const Text('Save to gallery'), onTap: () { Navigator.pop(c); export(false); }),
    ListTile(leading: const Icon(Icons.bolt), title: const Text('Quick save (720p, much faster)'), onTap: () { Navigator.pop(c); export(false, fast: true); }),
    ListTile(leading: const Icon(Icons.ios_share), title: const Text('Share'), onTap: () { Navigator.pop(c); export(true); }),
    ListTile(leading: const Icon(Icons.folder_special), title: const Text('Keep as draft only'), onTap: () { Navigator.pop(c); Store.save(r); toast('Draft saved in My projects'); }),
  ])));
  Future<AssetEntity?> pick() async {
    if (assets.isEmpty) { try { final p = await SharedPreferences.getInstance(); assets = await Gallery().videos(ids: (p.getStringList('albums') ?? []).toSet()); } catch (e) { toast('$e'); return null; } }
    if (!mounted) return null;
    return showModalBottomSheet<AssetEntity>(context: context, builder: (c) => GridView.builder(padding: const EdgeInsets.all(8),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 3, mainAxisSpacing: 6, crossAxisSpacing: 6), itemCount: assets.length,
      itemBuilder: (c, i) => GestureDetector(onTap: () => Navigator.pop(c, assets[i]), child: AssetEntityImage(assets[i], isOriginal: false, fit: BoxFit.cover))));
  }
  Future<void> replace(Seg s) async {
    final a = await pick(); if (a == null) return; final f = await a.file; if (f == null) return;
    setState(() { s.path = f.path; s.start = 0; s.maxDur = a.duration.toDouble(); s.dur = min(s.dur, a.duration.toDouble()); s.fx = null; }); _thumb(s); schedule();
  }
  Future<void> addClip() async {
    final a = await pick(); if (a == null) return; final f = await a.file; if (f == null) return;
    final s = Seg(f.path, grade: segs.isEmpty ? 'natural' : segs.last.grade, dur: min(2.0, a.duration.toDouble()), maxDur: a.duration.toDouble());
    setState(() { segs.add(s); sel = segs.length - 1; }); _thumb(s); schedule();
  }
  void split() {
    final st = starts(); int? i = sel;
    if (i == null) { for (var k = 0; k < segs.length; k++) { if (cur >= st[k] && cur < st[k] + Engine.segLen(segs[k])) i = k; } }
    if (i == null) { toast('Move the playhead over a clip'); return; }
    final ix = i; final s = segs[ix];
    if (s.reverse) { toast('Turn off Reverse to split'); return; }
    final u = cur - st[ix]; if (u < 0.3 || Engine.segLen(s) - u < 0.3) { toast('Move the playhead inside the clip first'); return; }
    final src = u * s.speed; final b = s.copy(); b.start = s.start + src; b.dur = s.dur - src; s.dur = src;
    setState(() { segs.insert(ix + 1, b); sel = ix; }); _thumb(b); schedule();
  }
  void move(int d) { final i = sel; if (i == null || i + d < 0 || i + d >= segs.length) return; setState(() { final s = segs.removeAt(i); segs.insert(i + d, s); sel = i + d; }); schedule(); }
  void trimL(Seg s, double dx) { final ds = dx / pxs * s.speed; final ns = max(0.0, min(s.start + ds, s.start + s.dur - 0.3)); setState(() { s.dur -= ns - s.start; s.start = ns; }); }
  void trimR(Seg s, double dx) { setState(() => s.dur = max(0.3, min(s.dur + dx / pxs * s.speed, max(0.3, s.maxDur - s.start)))); }
  String fmt(double t) => '${(t ~/ 60).toString().padLeft(2, '0')}:${(t % 60).toStringAsFixed(1).padLeft(4, '0')}';
  String winText(int j) { final w = Engine.windows(r); return j < w.length ? w[j][0] as String : ''; }
  void setWinText(int j, String v) {
    final w = Engine.windows(r); if (j >= w.length) return;
    if (r.mode == 'statement') { final k = r.statement.indexOf(w[j][0] as String); if (k >= 0) r.statement[k] = v; }
    else { final i0 = w[j][3] as int; final old = segs[i0].caption; for (var i = i0; i < segs.length && segs[i].caption == old; i++) { segs[i].caption = v; } }
  }
  Widget sl(String label, double v, double lo, double hi, void Function(double) chg, {bool end = true}) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
    Padding(padding: const EdgeInsets.only(top: 6), child: Text('$label   ${v.toStringAsFixed(2)}', style: const TextStyle(fontSize: 12))),
    Slider(min: lo, max: hi, value: v.clamp(lo, hi).toDouble(), onChanged: (x) => setState(() => chg(x)), onChangeEnd: end ? (x) => schedule() : null)]);
  Widget tb(IconData i, String l, VoidCallback f, {bool on = false}) => InkWell(onTap: f, child: SizedBox(width: 68, child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
    Icon(i, color: on ? accent : Colors.white, size: 24), const SizedBox(height: 4), Text(l, style: TextStyle(fontSize: 11, color: on ? accent : Colors.white70))])));
  Widget panel(String title, List<Widget> kids) => Container(color: card, constraints: const BoxConstraints(maxHeight: 270), child: Column(mainAxisSize: MainAxisSize.min, children: [
    Row(children: [Padding(padding: const EdgeInsets.only(left: 14), child: Text(title, style: const TextStyle(fontWeight: FontWeight.bold))), const Spacer(),
      IconButton(icon: const Icon(Icons.check_circle, color: accent), onPressed: () { setState(() => tool = ''); schedule(); })]),
    Flexible(child: SingleChildScrollView(padding: const EdgeInsets.fromLTRB(14, 0, 14, 12), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: kids)))]));
  // ---------- preview ----------
  Widget preview() => LayoutBuilder(builder: (c, bc) {
    final w = min(bc.maxWidth, bc.maxHeight * 9 / 16), h = w * 16 / 9;
    return Center(child: SizedBox(width: w, height: h, child: ClipRect(child: Stack(children: [
      Positioned.fill(child: GestureDetector(onTap: () => playing ? _pause() : _go(), child: _frame())),
      Positioned.fill(child: IgnorePointer(child: ValueListenableBuilder<double>(valueListenable: tickN, builder: (c, t, _) => _capLayer(t, w)))),
      if (!playing) IgnorePointer(child: Center(child: Container(padding: const EdgeInsets.all(10), decoration: const BoxDecoration(color: Colors.black45, shape: BoxShape.circle), child: const Icon(Icons.play_arrow, size: 36)))),
      if (ai >= 0 && ai < segs.length && segs[ai].reverse) const Positioned(left: 8, top: 8, child: Chip(label: Text('Reverse shows on export', style: TextStyle(fontSize: 10)), visualDensity: VisualDensity.compact)),
      if (tool == 'text') textHandle(w, h),
    ]))));
  });
  List<Seg> winSegs() {
    if (r.mode != 'story') return [];
    final w = Engine.windows(r); if (selWin >= w.length) return [];
    String k(Seg s) => '${s.caption.trim()}|${s.tx}|${s.ty}|${s.tsize}|${s.tcolor}|${s.pos}';
    final i0 = w[selWin][3] as int; final key = k(segs[i0]); final out = <Seg>[];
    for (var i = i0; i < segs.length && k(segs[i]) == key; i++) { out.add(segs[i]); } return out;
  }
  double _g(double? Function(Seg) f, double def) { final w = winSegs(); if (w.isNotEmpty && f(w.first) != null) return f(w.first)!; return def; }
  void _s(double v, double? Function(Seg) f, void Function(Seg, double) put, void Function(double) glob) { final w = winSegs(); if (w.isNotEmpty && f(w.first) != null) { for (final s in w) { put(s, v); } } else { glob(v); } }
  double gX() => _g((s) => s.tx, r.tx ?? 0.5);
  double gY() => _g((s) => s.ty, r.ty ?? (r.capPos == 'low' ? 0.76 : r.capPos == 'top' ? 0.2 : 0.5));
  double gW() => _g((s) => s.twidth, r.twidth);
  double gS() => _g((s) => s.tsize, r.tsize);
  double gL() => _g((s) => s.tls, r.tls ?? -0.2 * gS());
  void sX(double v) => _s(v, (s) => s.tx, (s, x) => s.tx = x, (x) { r.tx = x; for (final s in segs) { s.pos = null; } });
  void sY(double v) => _s(v, (s) => s.ty, (s, x) => s.ty = x, (x) { r.ty = x; for (final s in segs) { s.pos = null; } });
  void sW(double v) => _s(v, (s) => s.twidth, (s, x) => s.twidth = x, (x) => r.twidth = x);
  void sSize(double v) => _s(v, (s) => s.tsize, (s, x) => s.tsize = x, (x) => r.tsize = x);
  void sL(double v) => _s(v, (s) => s.tls, (s, x) => s.tls = x, (x) => r.tls = x);
  String gc() { final w = winSegs(); return (w.isNotEmpty && w.first.tcolor != null) ? w.first.tcolor! : r.tcolor; }
  void sCol(String h) { final w = winSegs(); if (w.isNotEmpty && w.first.tcolor != null) { for (final s in w) { s.tcolor = h; } } else { r.tcolor = h; } }
  Widget textHandle(double pw, double ph) {
    final ty = gY(), tx = gX(); final bw = max(60.0, gW() * pw);
    return Positioned(left: tx * pw - bw / 2, top: ty * ph - 22, width: bw, height: 44, child: Stack(clipBehavior: Clip.none, children: [
      Positioned.fill(child: GestureDetector(onPanUpdate: (d) => setState(() { sX((gX() + d.delta.dx / pw).clamp(0.05, 0.95).toDouble()); sY((gY() + d.delta.dy / ph).clamp(0.03, 0.97).toDouble()); }), onPanEnd: (_) => schedule(),
        child: Container(decoration: BoxDecoration(border: Border.all(color: Colors.white, width: 1.5), borderRadius: BorderRadius.circular(4)), child: const Center(child: Icon(Icons.open_with, color: Colors.white70, size: 16))))),
      Positioned(right: -12, bottom: -12, child: GestureDetector(onPanUpdate: (d) => setState(() => sSize((gS() + d.delta.dx * 0.4).clamp(16.0, 140.0).toDouble())), onPanEnd: (_) => schedule(),
        child: Container(width: 26, height: 26, decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle), child: const Icon(Icons.open_in_full, size: 14, color: Colors.black)))),
    ]));
  }
  Widget controls() => Padding(padding: const EdgeInsets.symmetric(horizontal: 8), child: Row(children: [
    IconButton(icon: Icon(playing ? Icons.pause : Icons.play_arrow), onPressed: () => playing ? _pause() : _go()),
    ValueListenableBuilder<double>(valueListenable: tickN, builder: (c, t, _) => Text('${fmt(t)} / ${fmt(total)}', style: const TextStyle(fontSize: 12, color: Colors.white70))), const Spacer(),
    IconButton(icon: const Icon(Icons.zoom_out, size: 20), onPressed: () => setState(() => pxs = max(24.0, pxs - 12))), IconButton(icon: const Icon(Icons.zoom_in, size: 20), onPressed: () => setState(() => pxs = min(140.0, pxs + 12))),
    Text('${segs.length} clips', style: const TextStyle(fontSize: 12, color: Colors.white54)), const SizedBox(width: 8)]));
  // ---------- timeline ----------
  Widget tile(int i, double lp, double st) {
    final s = segs[i]; final w = max(30.0, Engine.segLen(s) * pxs); final on = sel == i;
    Widget handle(bool left) => Positioned(left: left ? 0 : null, right: left ? null : 0, top: 0, bottom: 0, child: GestureDetector(
      onHorizontalDragUpdate: (d) => left ? trimL(s, d.delta.dx) : trimR(s, d.delta.dx), onHorizontalDragEnd: (_) { _thumb(s); schedule(); },
      child: Container(width: 16, decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.horizontal(left: Radius.circular(left ? 6 : 0), right: Radius.circular(left ? 0 : 6))), child: Icon(left ? Icons.chevron_left : Icons.chevron_right, size: 16, color: Colors.black))));
    return Positioned(left: lp + st * pxs, top: 22, child: GestureDetector(onTap: () { HapticFeedback.selectionClick(); setState(() { sel = on ? null : i; tool = ''; }); },
      child: Container(width: w - 2, height: 52, decoration: BoxDecoration(color: Colors.black26, borderRadius: BorderRadius.circular(6), border: Border.all(color: on ? Colors.white : Colors.transparent, width: 2),
        image: s.thumb == null ? null : DecorationImage(image: MemoryImage(s.thumb!), fit: BoxFit.cover)),
        child: on ? Stack(children: [handle(true), handle(false)]) : Align(alignment: Alignment.bottomLeft, child: Padding(padding: const EdgeInsets.all(3), child: Text('${i + 1}', style: const TextStyle(fontSize: 10, shadows: [Shadow(blurRadius: 3)])))))));
  }
  Widget timeline() {
    final st = starts(); final tot = total; final wins = Engine.windows(r);
    return SizedBox(height: 132, child: LayoutBuilder(builder: (c, bc) {
      final lp = bc.maxWidth / 2; final wd = lp * 2 + tot * pxs + 70;
      return Stack(children: [
        NotificationListener<ScrollNotification>(onNotification: (n) {
          if (n is ScrollStartNotification && n.dragDetails != null) { userScroll = true; if (playing) _pause(); }
          else if (n is ScrollUpdateNotification && userScroll) { final t = (sc.offset / pxs).clamp(0.0, tot).toDouble(); _seek(t); }
          else if (n is ScrollEndNotification) { userScroll = false; }
          return false;
        }, child: SingleChildScrollView(controller: sc, scrollDirection: Axis.horizontal, child: SizedBox(width: wd, height: 132, child: Stack(children: [
          for (var s = 0; s <= tot.ceil(); s++) Positioned(left: lp + s * pxs - 6, top: 2, child: Text('${s}s', style: const TextStyle(fontSize: 9, color: Colors.white38))),
          for (var i = 0; i < segs.length; i++) tile(i, lp, st[i]),
          Positioned(left: lp + tot * pxs + 6, top: 22, child: GestureDetector(onTap: addClip, child: Container(width: 46, height: 52, decoration: BoxDecoration(color: Colors.white12, borderRadius: BorderRadius.circular(6)), child: const Icon(Icons.add)))),
          for (var j = 0; j < wins.length; j++) Positioned(left: lp + (wins[j][1] as double) * pxs, top: 80, width: max(28.0, ((wins[j][2] as double) - (wins[j][1] as double)) * pxs - 2), height: 22,
            child: GestureDetector(onTap: () => setState(() { selWin = j; tool = 'text'; ttab = 'text'; sel = null; }), child: Container(padding: const EdgeInsets.symmetric(horizontal: 5), alignment: Alignment.centerLeft,
              decoration: BoxDecoration(color: selWin == j && tool == 'text' ? accent : const Color(0xFF6C5CE7), borderRadius: BorderRadius.circular(5)), child: Text(wins[j][0] as String, maxLines: 1, overflow: TextOverflow.clip, style: const TextStyle(fontSize: 10))))),
          if (r.music != null) Positioned(left: lp, top: 106, width: tot * pxs, height: 20, child: Container(padding: const EdgeInsets.symmetric(horizontal: 6), alignment: Alignment.centerLeft,
            decoration: BoxDecoration(color: const Color(0xFF1E8E6E), borderRadius: BorderRadius.circular(5)), child: const Text('Music', style: TextStyle(fontSize: 10)))),
        ])))),
        const Positioned.fill(child: IgnorePointer(child: Align(alignment: Alignment.center, child: SizedBox(width: 2, height: 132, child: ColoredBox(color: Colors.white))))),
      ]);
    }));
  }
  // ---------- toolbars and panels ----------
  Widget mainBar() => SizedBox(height: 70, child: ListView(scrollDirection: Axis.horizontal, children: [
    tb(Icons.add_box_outlined, 'Add clip', addClip), tb(Icons.text_fields, 'Text', () => setState(() { tool = 'text'; ttab = 'text'; selWin = min(selWin, max(0, Engine.windows(r).length - 1)); })),
    tb(Icons.music_note, 'Audio', () => setState(() => tool = 'audio')), tb(Icons.auto_awesome, 'Filters', () => setState(() => tool = 'filter')), tb(Icons.tune, 'Adjust', () => setState(() => tool = 'adjust')),
    tb(Icons.folder_special, 'Post kit', postKit)]));
  Widget clipBar() => SizedBox(height: 70, child: ListView(scrollDirection: Axis.horizontal, children: [
    tb(Icons.content_cut, 'Split', split), tb(Icons.speed, 'Speed', () => setState(() => tool = 'speed')), tb(Icons.auto_awesome, 'Filters', () => setState(() => tool = 'filter')), tb(Icons.tune, 'Adjust', () => setState(() => tool = 'adjust')),
    tb(Icons.swap_horiz, 'Replace', () => replace(segs[sel!])), tb(Icons.history, 'Reverse', () { setState(() => segs[sel!].reverse = !segs[sel!].reverse); schedule(); }, on: segs[sel!].reverse),
    tb(Icons.rotate_right, 'Rotate', () { setState(() => segs[sel!].rot = (segs[sel!].rot + 90) % 360); schedule(); }), tb(Icons.flip, 'Mirror', () { setState(() => segs[sel!].flip = !segs[sel!].flip); schedule(); }, on: segs[sel!].flip),
    tb(Icons.text_fields, 'Caption', () => setState(() { final w = Engine.windows(r); var j = 0; if (r.mode == 'story') { for (var k = 0; k < w.length; k++) { if ((w[k][3] as int) <= sel!) j = k; } } selWin = j; tool = 'text'; ttab = 'text'; })),
    tb(Icons.copy, 'Duplicate', () { setState(() { segs.insert(sel! + 1, segs[sel!].copy()); }); schedule(); }), tb(Icons.arrow_back, 'Move left', () => move(-1)), tb(Icons.arrow_forward, 'Move right', () => move(1)),
    tb(Icons.delete_outline, 'Delete', () { if (segs.length > 1) { setState(() { segs.removeAt(sel!); sel = null; }); schedule(); } }), tb(Icons.close, 'Done', () => setState(() => sel = null))]));
  Widget bottom() {
    if (tool == 'text') return textPanel();
    if (tool == 'audio') return audioPanel();
    if (tool == 'filter') return panel(sel == null ? 'Filters (all clips)' : 'Filters (this clip)', [Wrap(spacing: 8, children: [for (final g in Engine.grades.keys)
      ChoiceChip(label: Text(g), selected: targets().every((s) => s.grade == g), onSelected: (_) { setState(() { for (final s in targets()) { s.grade = g; } }); })]), SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Film grain'), value: r.grain, onChanged: (v) => setState(() => r.grain = v))]);
    if (tool == 'adjust') { final f = targets().first; return panel(sel == null ? 'Adjust (all clips)' : 'Adjust (this clip)', [
      sl('Brightness', f.bri, -0.3, 0.3, (v) { for (final s in targets()) { s.bri = v; } }), sl('Contrast', f.con, 0.7, 1.5, (v) { for (final s in targets()) { s.con = v; } }),
      sl('Saturation', f.sat, 0.0, 2.0, (v) { for (final s in targets()) { s.sat = v; } }), sl('Zoom', f.zoom, 1.0, 1.6, (v) { for (final s in targets()) { s.zoom = v; } })]); }
    if (tool == 'speed') { final f = targets().first; return panel('Speed', [sl('Speed', f.speed, 0.25, 2.0, (v) { for (final s in targets()) { s.speed = v; } })]); }
    if (sel != null && sel! < segs.length) return clipBar();
    return mainBar();
  }
  Widget audioPanel() => panel('Audio', [
    FilledButton.tonalIcon(onPressed: () async {
      if (r.music != null) { setState(() => r.music = null); schedule(); return; }
      final f = await FilePicker.platform.pickFiles(type: FileType.audio);
      if (f != null && f.files.single.path != null) { setState(() => r.music = f.files.single.path); schedule(); } }, icon: const Icon(Icons.music_note), label: Text(r.music == null ? 'Add music from phone' : 'Remove music')),
    if (r.music != null) sl('Music volume', r.musicVol, 0, 1, (v) => r.musicVol = v),
    SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Original clip sound'), value: r.orig, onChanged: (v) { setState(() => r.orig = v); schedule(); }),
    if (r.orig) sl('Original volume', r.origVol, 0, 1, (v) => r.origVol = v),
    if (r.voice != null) SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('AI voiceover'), value: r.voiceOn, onChanged: (v) { setState(() => r.voiceOn = v); schedule(); }),
  ]);
  Widget textPanel() {
    final wins = Engine.windows(r); if (selWin >= wins.length) selWin = max(0, wins.length - 1);
    Widget content;
    if (ttab == 'text') {
      content = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (wins.isEmpty) const Text('No text yet. Tap Add text.') else TextFormField(key: ValueKey('w$selWin${wins.length}'), initialValue: winText(selWin), maxLines: 3, decoration: const InputDecoration(labelText: 'Text (tap a purple bar on the timeline to pick another)'), onChanged: (v) { setWinText(selWin, v); schedule(); }),
        Row(children: [
          TextButton.icon(onPressed: () { setState(() { if (r.mode == 'statement') { if (r.statement.length < 8) { r.statement.add('New text'); selWin = r.statement.length - 1; } } else if (sel != null) { segs[sel!].caption = 'New text'; } else { toast('Select a clip first'); } }); schedule(); }, icon: const Icon(Icons.add), label: const Text('Add text')),
          TextButton.icon(onPressed: () { setState(() { if (r.mode == 'statement') { if (r.statement.length > 1 && selWin < r.statement.length) r.statement.removeAt(selWin); } else if (wins.isNotEmpty) { setWinText(selWin, ''); } }); schedule(); }, icon: const Icon(Icons.delete_outline), label: const Text('Delete text'))])]);
    } else if (ttab == 'font') {
      content = Wrap(spacing: 6, children: [for (final k in Engine.fonts.keys) ChoiceChip(label: Text(Engine.fonts[k]![0]), selected: r.tfont == k, onSelected: (_) { setState(() => r.tfont = k); schedule(); })]);
    } else if (ttab == 'style') {
      content = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Color', style: TextStyle(fontSize: 12)), const SizedBox(height: 6),
        Wrap(spacing: 8, children: [for (final h in swatches) GestureDetector(onTap: () { setState(() => sCol(h)); schedule(); }, child: Container(width: 34, height: 34,
          decoration: BoxDecoration(color: Color(int.parse('FF$h', radix: 16)), shape: BoxShape.circle, border: Border.all(color: gc() == h ? accent : Colors.white24, width: 3))))]),
        TextFormField(key: ValueKey(gc()), initialValue: gc(), decoration: const InputDecoration(labelText: 'Hex color, e.g. FBFCD3'), onChanged: (v) { if (RegExp(r'^[0-9a-fA-F]{6}$').hasMatch(v)) { setState(() => sCol(v.toUpperCase())); schedule(); } }),
        Wrap(spacing: 8, children: [for (final a in const ['none', 'fade', 'slide']) ChoiceChip(label: Text('Animation: $a'), selected: r.tanim == a, onSelected: (_) { setState(() => r.tanim = a); schedule(); })]),
        SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Shadow'), value: r.tshadow, onChanged: (v) { setState(() => r.tshadow = v); schedule(); }),
        SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Outline'), value: r.toutline, onChanged: (v) { setState(() => r.toutline = v); schedule(); }),
        SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Background box'), value: r.tbox, onChanged: (v) { setState(() => r.tbox = v); schedule(); }),
        SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('UPPERCASE'), value: r.tupper, onChanged: (v) { setState(() => r.tupper = v); schedule(); })]);
    } else {
      content = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Tip: drag the white box on the video to move the text.', style: TextStyle(fontSize: 12, color: Colors.white54)),
        sl('Size', gS(), 16, 140, (v) => sSize(v)), sl('Text width', gW(), 0.3, 0.95, (v) => sW(v)), sl('Line spacing', gL(), -60, 80, (v) => sL(v)),
        sl('Position X', gX(), 0.05, 0.95, (v) => sX(v)), sl('Position Y', gY(), 0.03, 0.97, (v) => sY(v))]);
    }
    return panel('Text', [
      Row(children: [for (final t in const [['text', 'Text'], ['font', 'Font'], ['style', 'Style'], ['layout', 'Layout']]) Padding(padding: const EdgeInsets.only(right: 8), child: ChoiceChip(label: Text(t[1]), selected: ttab == t[0], onSelected: (_) => setState(() => ttab = t[0])))]),
      content]);
  }
  void postKit() {
    final txt = '${r.post}\n\n${r.tags.map((t) => "#$t").join(" ")}${r.musicIdea.isEmpty ? "" : "\n\nMusic idea: ${r.musicIdea}"}';
    showDialog(context: context, builder: (c) => AlertDialog(title: const Text('Caption + hashtags'), content: SelectableText(txt), actions: [TextButton(onPressed: () { Clipboard.setData(ClipboardData(text: txt)); Navigator.pop(c); }, child: const Text('Copy'))]));
  }
  @override Widget build(BuildContext context) => Scaffold(backgroundColor: bg,
    appBar: AppBar(backgroundColor: bg, title: Text(r.title, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16)), actions: [
      IconButton(icon: const Icon(Icons.undo), onPressed: hp > 0 ? () => restore(hp - 1) : null), IconButton(icon: const Icon(Icons.redo), onPressed: hp < hist.length - 1 ? () => restore(hp + 1) : null),
      Padding(padding: const EdgeInsets.only(right: 10), child: FilledButton(onPressed: exportSheet, style: FilledButton.styleFrom(backgroundColor: accent), child: const Text('Export')))]),
    body: Column(children: [Expanded(child: preview()), controls(), timeline(), SafeArea(top: false, child: bottom())]));
}
