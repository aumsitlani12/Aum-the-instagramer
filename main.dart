import 'dart:io';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'editor.dart';
import 'package:file_picker/file_picker.dart';
import 'clone.dart';
import 'engine.dart';
import 'face.dart';
import 'gallery.dart';
import 'gemini.dart';
import 'projects.dart';
import 'store.dart';
import 'models.dart';

const kBg = Color(0xFF0B0714), kPink = Color(0xFFFF2E93), kViolet = Color(0xFF7C4DFF), kOrange = Color(0xFFFF9F40);
void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(MaterialApp(title: 'Aum the Instagramer', debugShowCheckedModeBanner: false,
    theme: ThemeData.dark(useMaterial3: true).copyWith(scaffoldBackgroundColor: kBg, colorScheme: ColorScheme.fromSeed(seedColor: kPink, brightness: Brightness.dark),
      inputDecorationTheme: InputDecorationTheme(filled: true, fillColor: Colors.white.withOpacity(0.05), border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none))),
    home: const Home()));
}

class Home extends StatefulWidget { const Home({super.key}); @override State<Home> createState() => _H(); }
class _H extends State<Home> with TickerProviderStateMixin {
  final topic = TextEditingController(), key = TextEditingController(), extra = TextEditingController(), link = TextEditingController();
  String status = '', niche = 'Mixed'; bool voice = false, onlyMe = false, noText = false, refAudio = true, showKey = false;
  String? refPath, refThumb; double refSecs = 0; int me = 0; Set<String> sel = {}; bool busy = false;
  late final AnimationController intro = AnimationController(vsync: this, duration: const Duration(milliseconds: 1200))..forward();
  late final AnimationController glow = AnimationController(vsync: this, duration: const Duration(seconds: 7))..repeat(reverse: true);
  static const quick = ['Match every cut exactly', 'Keep my face centered', 'Prefer my best-looking clips', 'More energetic shots first', 'Slow-mo on the final shot', 'Avoid dark clips'];

  @override void initState() {
    super.initState();
    SharedPreferences.getInstance().then((p) {
      key.text = p.getString('key') ?? ''; extra.text = p.getString('extra') ?? ''; topic.text = p.getString('topic') ?? '';
      sel = (p.getStringList('albums') ?? []).toSet(); me = (p.getStringList('me') ?? []).length; onlyMe = p.getBool('onlyMe') ?? false;
      noText = p.getBool('noText') ?? false; refAudio = p.getBool('refAudio') ?? true; voice = p.getBool('voice') ?? false; niche = p.getString('niche') ?? 'Mixed';
      if (mounted) setState(() {});
    });
  }
  @override void dispose() { intro.dispose(); glow.dispose(); topic.dispose(); key.dispose(); extra.dispose(); link.dispose(); super.dispose(); }
  Future<void> remember(String k, Object v) async { final p = await SharedPreferences.getInstance(); if (v is bool) { await p.setBool(k, v); } else { await p.setString(k, v.toString()); } }
  void snack(String m) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m), behavior: SnackBarBehavior.floating)); }

  Future<void> go() async {
    HapticFeedback.mediumImpact(); FocusScope.of(context).unfocus();
    setState(() { busy = true; status = 'Scanning your gallery...'; });
    try {
      final p = await SharedPreferences.getInstance(); await p.setString('key', key.text.trim()); await p.setString('extra', extra.text); await p.setString('topic', topic.text); await p.setString('niche', niche);
      final g = Gallery(); final all = await g.videos(ids: sel);
      setState(() => status = 'Found ${all.length} clips');
      var pool = all;
      if (!onlyMe) {
        setState(() => status = 'Finding clips with you in them...');
        pool = await Face.mine(all, key.text.trim(), (t) => setState(() => status = t));
        if (pool.length < 3) pool = await g.withPerson(all);
        if (pool.length < 3) pool = all;
      }
      pool = [...pool]..shuffle();
      Reel? ref;
      if (refPath != null) {
        if (key.text.trim().isEmpty) snack('No Gemini key: copying the exact cuts and timing, but clips cannot be matched by look.');
        ref = await Clone.run(refPath!, pool, key.text.trim(), (t) { if (mounted) setState(() => status = t); }, more: all, noText: noText, refAudio: refAudio, extra: extra.text);
        if (ref == null) snack('Could not copy the reference (${Ai.lastError}). Making an original reel instead.');
      }
      setState(() => status = 'Directing your reel...');
      final past = p.getStringList('past') ?? [];
      final avoid = p.getStringList('pastTexts') ?? [];
      final reel = ref ?? await Gemini(key.text.trim()).concept(niche, topic.text, '', past, pool.length, avoid, extra: extra.text);
      if (ref == null) { final said = (reel.mode == 'story' ? reel.captions : reel.statement).where((x) => x.trim().isNotEmpty).join(' / '); if (said.isNotEmpty) await p.setStringList('pastTexts', [said, ...avoid].take(60).toList()); }
      if (ref == null) {
        await p.setStringList('past', (past + [reel.style]).reversed.take(20).toList());
        if (voice && !noText) { setState(() => status = 'Recording AI voiceover...'); await Gemini(key.text.trim()).speak(reel); }
        final per = reel.voiceSecs > 0 ? ((reel.voiceSecs + 0.5) / reel.clips).clamp(0.8, 4.0).toDouble() : reel.pace;
        var made = 0, longBudget = 2;
        for (var round = 0; round < 4 && made < reel.clips; round++) {
          for (final a in pool) {
            if (made >= reel.clips) break;
            final f = await a.file; if (f == null) continue;
            final d = min(per, a.duration.toDouble()); double st;
            if (a.duration > 12 && longBudget > 0 && round == 0) { longBudget--; setState(() => status = 'Picking best moment...'); final ms = await g.moments(a, k: 1); st = min(ms.first, max(0.0, a.duration - d)); }
            else { st = max(0.0, (a.duration - d) * Random().nextDouble()); }
            reel.segs.add(Seg(f.path, caption: reel.mode == 'story' ? reel.captions[(made * reel.captions.length ~/ reel.clips).clamp(0, reel.captions.length - 1)] : '', grade: reel.grade, dur: d, start: st, maxDur: a.duration.toDouble())); made++;
          }
        }
      }
      if (noText) { reel.statement = []; reel.captions = []; for (final s in reel.segs) { s.caption = ''; } }
      setState(() => status = 'Framing you in each shot...');
      var hit = 0, seen = 0;
      for (final s in reel.segs) { final fa = await g.faceAt(s.path, s.start); if (fa != null) { s.fx = fa[0]; seen++; if (ref == null && fa[1] > 0.3 && fa[1] < 0.7) { s.pos = fa[1] < 0.5 ? 'low' : 'top'; hit++; } } }
      if (ref == null) reel.capPos = (seen > 0 && hit * 2 > seen) ? 'low' : 'mid';
      if (reel.segs.isEmpty) throw 'No usable clips found';
      if (mounted && reel.fallback) snack('Offline idea used. Gemini said: ${Ai.lastError.isEmpty ? "no key" : Ai.lastError}');
      await Store.save(reel);
      if (!mounted) return;
      await Navigator.push(context, PageRouteBuilder(transitionDuration: const Duration(milliseconds: 350), pageBuilder: (_, a, __) => FadeTransition(opacity: a, child: Editor(reel, all))));
    } catch (e) { snack('$e'); }
    if (mounted) setState(() { busy = false; status = ''; });
  }
  Future<void> pickAlbums() async {
    try {
      final list = await Gallery().albums(); if (!mounted) return;
      await showModalBottomSheet(context: context, backgroundColor: const Color(0xFF16101F), builder: (c) => StatefulBuilder(builder: (c, set) => ListView(children: [
        const ListTile(title: Text('Where are your own clips?', style: TextStyle(fontWeight: FontWeight.bold))),
        for (final p in list.where((p) => !p.isAll)) CheckboxListTile(title: Text(p.name), value: sel.contains(p.id), onChanged: (v) { set(() { if (v == true) { sel.add(p.id); } else { sel.remove(p.id); } }); setState(() {}); }),
      ])));
      (await SharedPreferences.getInstance()).setStringList('albums', sel.toList());
    } catch (e) { snack('$e'); }
  }
  Future<void> pickRef() async {
    final r = await FilePicker.platform.pickFiles(type: FileType.video);
    if (r == null || r.files.single.path == null) return;
    final path = r.files.single.path!; setState(() { refPath = path; refThumb = null; });
    final t = await Engine.frame(path, 0.5, w: 240); if (mounted) setState(() => refThumb = t);
  }
  Future<void> teachFace() async {
    final ok = await showDialog<bool>(context: context, builder: (c) => AlertDialog(title: const Text('Teach Aum your face'),
      content: const Text('Aum sends small copies of your selfies, plus one frame from each clip it checks, to Gemini (Google) to find clips of you. On the free Gemini tier Google may use this content to improve its products. Nothing else leaves your phone. Pick 3 to 5 clear, solo selfies.'),
      actions: [TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')), FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('I agree, pick selfies'))]));
    if (ok != true) return;
    final n = await Face.setup(); if (mounted) setState(() => me = n);
  }

  // ---------- premium building blocks ----------
  Widget appear(int i, Widget c) {
    final a = CurvedAnimation(parent: intro, curve: Interval(min(0.6, i * 0.07), min(1.0, 0.35 + i * 0.07), curve: Curves.easeOutCubic));
    return FadeTransition(opacity: a, child: SlideTransition(position: Tween(begin: const Offset(0, 0.07), end: Offset.zero).animate(a), child: c));
  }
  Widget card(Widget child, {EdgeInsets pad = const EdgeInsets.all(16), Color? tint}) => Container(width: double.infinity, margin: const EdgeInsets.only(bottom: 14), padding: pad,
    decoration: BoxDecoration(borderRadius: BorderRadius.circular(24), color: (tint ?? Colors.white).withOpacity(0.055), border: Border.all(color: (tint ?? Colors.white).withOpacity(0.12))), child: child);
  Widget label(IconData i, String t, [String? sub]) => Padding(padding: const EdgeInsets.only(bottom: 10), child: Row(children: [
    Container(padding: const EdgeInsets.all(7), decoration: BoxDecoration(gradient: const LinearGradient(colors: [kPink, kViolet]), borderRadius: BorderRadius.circular(10)), child: Icon(i, size: 16, color: Colors.white)), const SizedBox(width: 10),
    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(t, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)), if (sub != null) Text(sub, style: const TextStyle(fontSize: 11.5, color: Colors.white54))]))]));
  Widget toggle(IconData i, String t, String sub, bool v, void Function(bool) f) => InkWell(borderRadius: BorderRadius.circular(16), onTap: busy ? null : () { HapticFeedback.selectionClick(); f(!v); }, child: Padding(padding: const EdgeInsets.symmetric(vertical: 6), child: Row(children: [
    AnimatedContainer(duration: const Duration(milliseconds: 250), padding: const EdgeInsets.all(9), decoration: BoxDecoration(color: v ? kPink.withOpacity(0.25) : Colors.white10, borderRadius: BorderRadius.circular(12)), child: Icon(i, size: 18, color: v ? kPink : Colors.white60)), const SizedBox(width: 12),
    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(t, style: const TextStyle(fontWeight: FontWeight.w600)), Text(sub, style: const TextStyle(fontSize: 11.5, color: Colors.white54))])),
    Switch(value: v, activeColor: kPink, onChanged: busy ? null : (x) { HapticFeedback.selectionClick(); f(x); })])));
  Widget gradBtn(String t, IconData i, VoidCallback? f) => GestureDetector(onTap: f, child: AnimatedContainer(duration: const Duration(milliseconds: 250), height: 58, alignment: Alignment.center,
    decoration: BoxDecoration(borderRadius: BorderRadius.circular(20), gradient: LinearGradient(colors: f == null ? [Colors.white12, Colors.white12] : [kPink, kViolet, kOrange]), boxShadow: f == null ? [] : [BoxShadow(color: kPink.withOpacity(0.45), blurRadius: 24, offset: const Offset(0, 8))]),
    child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [Icon(i, size: 22), const SizedBox(width: 10), Flexible(child: Text(t, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)))])));
  Widget outBtn(IconData i, String t, VoidCallback? f) => Padding(padding: const EdgeInsets.only(bottom: 8), child: OutlinedButton.icon(onPressed: f, icon: Icon(i, size: 18), label: Align(alignment: Alignment.centerLeft, child: Text(t)),
    style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(50), side: const BorderSide(color: Colors.white12), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)))));

  Widget reference() => card(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
    label(Icons.movie_filter_rounded, 'Reference reel', 'Aum rebuilds it shot by shot with your clips'),
    GestureDetector(onTap: busy ? null : pickRef, onLongPress: busy ? null : () => setState(() { refPath = null; refThumb = null; }), child: AnimatedContainer(duration: const Duration(milliseconds: 300), height: refPath == null ? 92 : 120,
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(18), color: Colors.white.withOpacity(0.05), border: Border.all(color: refPath == null ? Colors.white24 : kPink, width: refPath == null ? 1 : 1.6)),
      child: refPath == null ? const Center(child: Column(mainAxisSize: MainAxisSize.min, children: [Icon(Icons.add_circle_outline_rounded, size: 30, color: kPink), SizedBox(height: 6), Text('Tap to add a reference video')]))
        : Row(children: [
          Padding(padding: const EdgeInsets.all(8), child: ClipRRect(borderRadius: BorderRadius.circular(12), child: AspectRatio(aspectRatio: 9 / 16, child: refThumb != null && File(refThumb!).existsSync() ? Image.file(File(refThumb!), fit: BoxFit.cover) : const ColoredBox(color: Colors.black26, child: Icon(Icons.movie))))),
          Expanded(child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [const Text('Reference ready', style: TextStyle(fontWeight: FontWeight.w700)), Text(refPath!.split('/').last, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11.5, color: Colors.white54)), const SizedBox(height: 4), const Text('Tap to change  |  hold to remove', style: TextStyle(fontSize: 11, color: Colors.white38))])),
          const Padding(padding: EdgeInsets.only(right: 14), child: Icon(Icons.check_circle_rounded, color: kPink))]))),
    const Padding(padding: EdgeInsets.only(top: 8), child: Text('Instagram links cannot be opened by apps. Save or screen-record the reel and attach it here.', style: TextStyle(fontSize: 11.5, color: Colors.white38)))]), tint: refPath == null ? null : kPink);

  Widget instructions() => card(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
    label(Icons.auto_awesome_rounded, 'Extra instructions for Gemini', 'Write anything you want it to follow (optional)'),
    TextField(controller: extra, enabled: !busy, minLines: 3, maxLines: 6, maxLength: 600, onChanged: (v) => remember('extra', v), decoration: const InputDecoration(hintText: 'e.g. Use clips from the gym first, keep me centered, skip anything dark or blurry...')),
    Wrap(spacing: 8, runSpacing: 0, children: [for (final q in quick) ActionChip(label: Text(q, style: const TextStyle(fontSize: 11.5)), side: const BorderSide(color: Colors.white12), backgroundColor: Colors.white.withOpacity(0.04), onPressed: busy ? null : () {
      HapticFeedback.selectionClick(); final t = extra.text.trim(); if (t.toLowerCase().contains(q.toLowerCase())) return; extra.text = t.isEmpty ? '$q.' : '$t $q.'; extra.selection = TextSelection.collapsed(offset: extra.text.length); remember('extra', extra.text); setState(() {}); })])]));

  Widget options() => card(Column(children: [
    toggle(Icons.subtitles_off_rounded, 'No text on screen', 'Exact copy of the reference, without any captions. Add your own later.', noText, (v) { setState(() => noText = v); remember('noText', v); }),
    const Divider(height: 14, color: Colors.white10),
    toggle(Icons.graphic_eq_rounded, 'Use the reference audio', 'Keeps the original song and beat so every cut lands in sync.', refAudio, (v) { setState(() => refAudio = v); remember('refAudio', v); }),
    const Divider(height: 14, color: Colors.white10),
    toggle(Icons.record_voice_over_rounded, 'AI voiceover', 'Only for original reels (not copies).', voice, (v) { setState(() => voice = v); remember('voice', v); }),
    const Divider(height: 14, color: Colors.white10),
    toggle(Icons.bolt_rounded, 'My folder has only my clips', 'Skips the face check: much faster.', onlyMe, (v) { setState(() => onlyMe = v); remember('onlyMe', v); })]));

  Widget ideas() => AnimatedSize(duration: const Duration(milliseconds: 300), curve: Curves.easeOutCubic, child: refPath != null ? const SizedBox(width: double.infinity) : card(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
    label(Icons.lightbulb_rounded, 'Original idea', 'No reference? Aum invents a fresh reel'),
    Wrap(spacing: 8, children: [for (final n in ['Mixed', 'Gym', 'Lifestyle', 'Travel', 'Fashion', 'Motivation', 'Comedy']) ChoiceChip(label: Text(n), selected: niche == n, selectedColor: kPink.withOpacity(0.35), onSelected: busy ? null : (_) { HapticFeedback.selectionClick(); setState(() => niche = n); })]), const SizedBox(height: 10),
    TextField(controller: topic, enabled: !busy, decoration: const InputDecoration(hintText: 'Topic (empty = surprise me)'))])));

  Widget setup() => card(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
    label(Icons.tune_rounded, 'Setup'),
    TextField(controller: key, enabled: !busy, obscureText: !showKey, decoration: InputDecoration(hintText: 'Gemini API key', prefixIcon: const Icon(Icons.key_rounded, size: 20), suffixIcon: IconButton(icon: Icon(showKey ? Icons.visibility_off : Icons.visibility, size: 20), onPressed: () => setState(() => showKey = !showKey)))), const SizedBox(height: 12),
    outBtn(Icons.face_rounded, me == 0 ? 'Teach Aum my face (only my clips)' : 'My face saved ($me selfies). Tap to redo', busy ? null : teachFace),
    outBtn(Icons.folder_open_rounded, sel.isEmpty ? 'Clips source: Auto (camera clips)' : 'Clips source: ${sel.length} album(s)', busy ? null : pickAlbums),
    outBtn(Icons.folder_special_rounded, 'My projects (drafts)', busy ? null : () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ProjectsPage())))]));

  Widget header() => Padding(padding: const EdgeInsets.fromLTRB(4, 18, 4, 22), child: Row(children: [
    Container(width: 54, height: 54, decoration: BoxDecoration(borderRadius: BorderRadius.circular(18), gradient: const LinearGradient(colors: [kOrange, kPink, kViolet], begin: Alignment.topLeft, end: Alignment.bottomRight), boxShadow: [BoxShadow(color: kPink.withOpacity(0.5), blurRadius: 20)]), child: const Icon(Icons.play_arrow_rounded, size: 34)),
    const SizedBox(width: 14), Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      ShaderMask(shaderCallback: (r) => const LinearGradient(colors: [kOrange, kPink, kViolet]).createShader(r), child: const Text('Aum', style: TextStyle(fontSize: 30, fontWeight: FontWeight.w900, height: 1.0, color: Colors.white))),
      const Text('the Instagramer  |  your AI reel director', style: TextStyle(fontSize: 12.5, color: Colors.white60))]))]));

  @override Widget build(BuildContext context) => Scaffold(body: Stack(children: [
    AnimatedBuilder(animation: glow, builder: (c, _) => Positioned.fill(child: DecoratedBox(decoration: BoxDecoration(gradient: RadialGradient(center: Alignment(-0.8 + glow.value * 1.2, -1.0), radius: 1.3, colors: [kViolet.withOpacity(0.28), kBg]))))),
    AnimatedBuilder(animation: glow, builder: (c, _) => Positioned.fill(child: DecoratedBox(decoration: BoxDecoration(gradient: RadialGradient(center: Alignment(0.9 - glow.value * 1.2, 1.0), radius: 1.1, colors: [kPink.withOpacity(0.18), Colors.transparent]))))),
    SafeArea(child: Column(children: [
      Expanded(child: ListView(padding: const EdgeInsets.fromLTRB(18, 0, 18, 12), physics: const BouncingScrollPhysics(), children: [
        appear(0, header()), appear(1, reference()), appear(2, instructions()), appear(3, options()), appear(4, ideas()), appear(5, setup())])),
      Container(padding: const EdgeInsets.fromLTRB(18, 10, 18, 14), decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Colors.transparent, kBg.withOpacity(0.95)])), child: Column(mainAxisSize: MainAxisSize.min, children: [
        AnimatedSize(duration: const Duration(milliseconds: 250), child: busy ? Padding(padding: const EdgeInsets.only(bottom: 10), child: Column(children: [ClipRRect(borderRadius: BorderRadius.circular(8), child: const LinearProgressIndicator(minHeight: 4, color: kPink, backgroundColor: Colors.white10)), const SizedBox(height: 8),
          AnimatedSwitcher(duration: const Duration(milliseconds: 250), child: Text(status, key: ValueKey(status), textAlign: TextAlign.center, style: const TextStyle(fontSize: 12.5, color: Colors.white70)))])) : const SizedBox(width: double.infinity)),
        gradBtn(busy ? 'Working...' : (refPath != null ? 'Copy this reel with my clips' : 'Make my reel'), busy ? Icons.hourglass_top_rounded : Icons.auto_fix_high_rounded, busy ? null : go)]))])),
  ]));
}
