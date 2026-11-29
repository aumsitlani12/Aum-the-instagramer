import 'dart:math';
import 'package:flutter/material.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'editor.dart';
import 'package:file_picker/file_picker.dart';
import 'clone.dart';
import 'face.dart';
import 'gallery.dart';
import 'gemini.dart';
import 'projects.dart';
import 'store.dart';
import 'models.dart';
void main() => runApp(MaterialApp(title: 'Aum the Instagramer', debugShowCheckedModeBanner: false,
  theme: ThemeData.dark(useMaterial3: true).copyWith(colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFFFF2E93), brightness: Brightness.dark)), home: const Home()));
class Home extends StatefulWidget { const Home({super.key}); @override State<Home> createState() => _H(); }
class _H extends State<Home> {
  final topic = TextEditingController(), key = TextEditingController(), link = TextEditingController();
  String status = '', niche = 'Mixed'; bool voice = false, onlyMe = false; String? refPath; int me = 0; Set<String> sel = {}; bool busy = false;
  @override void initState() { super.initState(); SharedPreferences.getInstance().then((p) { key.text = p.getString('key') ?? ''; sel = (p.getStringList('albums') ?? []).toSet(); me = (p.getStringList('me') ?? []).length; onlyMe = p.getBool('onlyMe') ?? false; setState(() {}); }); }
  Future<void> go() async {
    setState(() { busy = true; status = 'Scanning your gallery...'; });
    try {
      final p = await SharedPreferences.getInstance(); await p.setString('key', key.text.trim());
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
      if (refPath != null && key.text.trim().isNotEmpty) {
        ref = await Clone.run(refPath!, pool, key.text.trim(), (t) => setState(() => status = t));
        if (ref == null && mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not copy the reference (${Ai.lastError}). Making an original reel instead.')));
      }
      setState(() => status = 'Directing your reel...');
      final past = p.getStringList('past') ?? [];
      final avoid = p.getStringList('pastTexts') ?? [];
      final reel = ref ?? await Gemini(key.text.trim()).concept(niche, topic.text, '', past, pool.length, avoid);
      if (ref == null) { final said = (reel.mode == 'story' ? reel.captions : reel.statement).where((x) => x.trim().isNotEmpty).join(' / '); if (said.isNotEmpty) await p.setStringList('pastTexts', [said, ...avoid].take(60).toList()); }
      if (ref == null) {
      await p.setStringList('past', (past + [reel.style]).reversed.take(20).toList());
      if (voice) { setState(() => status = 'Recording AI voiceover...'); await Gemini(key.text.trim()).speak(reel); }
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
      setState(() => status = 'Framing you in each shot...');
      var hit = 0, seen = 0;
      for (final s in reel.segs) { final fa = await g.faceAt(s.path, s.start); if (fa != null) { s.fx = fa[0]; seen++; if (ref == null && fa[1] > 0.3 && fa[1] < 0.7) { s.pos = fa[1] < 0.5 ? 'low' : 'top'; hit++; } } }
      if (ref == null) reel.capPos = (seen > 0 && hit * 2 > seen) ? 'low' : 'mid';
      if (reel.segs.isEmpty) throw 'No usable clips found';
      if (mounted && reel.fallback) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Offline idea used. Gemini said: ${Ai.lastError.isEmpty ? "no key" : Ai.lastError}')));
      await Store.save(reel);
      if (!mounted) return;
      await Navigator.push(context, MaterialPageRoute(builder: (_) => Editor(reel, all)));
    } catch (e) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e'))); }
    if (mounted) setState(() { busy = false; status = ''; });
  }
  Future<void> pickAlbums() async {
    try {
      final list = await Gallery().albums(); if (!mounted) return;
      await showModalBottomSheet(context: context, builder: (c) => StatefulBuilder(builder: (c, set) => ListView(children: [
        const ListTile(title: Text('Where are your own clips?')),
        for (final p in list.where((p) => !p.isAll)) CheckboxListTile(title: Text(p.name), value: sel.contains(p.id), onChanged: (v) { set(() { if (v == true) { sel.add(p.id); } else { sel.remove(p.id); } }); setState(() {}); }),
      ])));
      (await SharedPreferences.getInstance()).setStringList('albums', sel.toList());
    } catch (e) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e'))); }
  }
  Future<void> pickRef() async {
    final r = await FilePicker.platform.pickFiles(type: FileType.video);
    if (r != null && r.files.single.path != null) setState(() => refPath = r.files.single.path);
  }
  Future<void> teachFace() async {
    final ok = await showDialog<bool>(context: context, builder: (c) => AlertDialog(title: const Text('Teach Aum your face'),
      content: const Text('Aum sends small copies of your selfies, plus one frame from each clip it checks, to Gemini (Google) to find clips of you. On the free Gemini tier Google may use this content to improve its products. Nothing else leaves your phone. Pick 3 to 5 clear, solo selfies.'),
      actions: [TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')), FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('I agree, pick selfies'))]));
    if (ok != true) return;
    final n = await Face.setup(); if (mounted) setState(() => me = n);
  }
  @override Widget build(BuildContext context) => Scaffold(body: SafeArea(child: ListView(padding: const EdgeInsets.all(20), children: [
    const SizedBox(height: 20), const Text('Aum the Instagramer', style: TextStyle(fontSize: 30, fontWeight: FontWeight.w800)),
    const Text('Your AI reel director'), const SizedBox(height: 24),
    Wrap(spacing: 8, children: [for (final n in ['Mixed', 'Gym', 'Lifestyle', 'Travel', 'Fashion', 'Motivation', 'Comedy']) ChoiceChip(label: Text(n), selected: niche == n, onSelected: (_) => setState(() => niche = n))]), const SizedBox(height: 12),
    TextField(controller: topic, decoration: const InputDecoration(labelText: 'Topic (empty = surprise me)', border: OutlineInputBorder())), const SizedBox(height: 12),
    OutlinedButton.icon(onPressed: busy ? null : pickRef, onLongPress: () => setState(() => refPath = null), icon: const Icon(Icons.movie_filter), label: Text(refPath == null ? 'Copy a reel: attach its screen recording' : 'Reference attached (hold to remove)')),
    const Padding(padding: EdgeInsets.fromLTRB(4, 4, 4, 12), child: Text('Instagram links cannot be opened by apps. Screen-record the reel on your phone and attach it here.', style: TextStyle(fontSize: 12))),
    TextField(controller: key, obscureText: true, decoration: const InputDecoration(labelText: 'Gemini API key', border: OutlineInputBorder())), const SizedBox(height: 20),
    OutlinedButton.icon(onPressed: busy ? null : teachFace, icon: const Icon(Icons.face), label: Text(me == 0 ? 'Teach Aum my face (only my clips)' : 'My face saved ($me selfies). Tap to redo')),
    OutlinedButton.icon(onPressed: busy ? null : pickAlbums, icon: const Icon(Icons.folder_open), label: Text(sel.isEmpty ? 'Clips source: Auto (camera clips)' : 'Clips source: ${sel.length} album(s)')),
    SwitchListTile(title: const Text('AI voiceover (needs Gemini key)'), value: voice, onChanged: (v) => setState(() => voice = v)),
    SwitchListTile(title: const Text('My folder has only my clips (skip face check, faster)'), value: onlyMe, onChanged: (v) async { setState(() => onlyMe = v); (await SharedPreferences.getInstance()).setBool('onlyMe', v); }),
    OutlinedButton.icon(onPressed: busy ? null : () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ProjectsPage())), icon: const Icon(Icons.folder_special), label: const Text('My projects (drafts)')),
    const SizedBox(height: 8),
    FilledButton(onPressed: busy ? null : go, child: Padding(padding: const EdgeInsets.all(14), child: Text(busy ? status : 'Make my reel'))),
  ])));
}
