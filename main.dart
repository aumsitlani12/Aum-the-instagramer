import 'dart:math';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'editor.dart';
import 'gallery.dart';
import 'gemini.dart';
import 'models.dart';
void main() => runApp(MaterialApp(title: 'Aum the Instagramer', debugShowCheckedModeBanner: false,
  theme: ThemeData.dark(useMaterial3: true).copyWith(colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFFFF2E93), brightness: Brightness.dark)), home: const Home()));
class Home extends StatefulWidget { const Home({super.key}); @override State<Home> createState() => _H(); }
class _H extends State<Home> {
  final topic = TextEditingController(), key = TextEditingController(), link = TextEditingController();
  String status = '', niche = 'Mixed'; bool busy = false;
  @override void initState() { super.initState(); SharedPreferences.getInstance().then((p) => key.text = p.getString('key') ?? ''); }
  Future<void> go() async {
    setState(() { busy = true; status = 'Scanning your gallery...'; });
    try {
      final p = await SharedPreferences.getInstance(); await p.setString('key', key.text.trim());
      final g = Gallery(); final all = await g.videos();
      setState(() => status = 'Finding clips with you in them...');
      final mine = await g.withPerson(all); final pool = (mine.length >= 3 ? mine : all)..shuffle();
      setState(() => status = 'Directing your reel...');
      final past = p.getStringList('past') ?? [];
      final reel = await Gemini(key.text.trim()).concept('$niche reel. ${topic.text}', link.text, past, pool.length);
      await p.setStringList('past', (past + [reel.style]).reversed.take(20).toList());
      for (var i = 0; i < reel.captions.length; i++) {
        final a = pool[i % pool.length]; final f = await a.file; if (f == null) continue;
        final d = min(reel.pace, a.duration.toDouble());
        reel.segs.add(Seg(f.path, caption: reel.captions[i], grade: reel.grade, dur: d, start: max(0.0, (a.duration - d) * Random().nextDouble()), capBottom: i.isOdd, maxDur: a.duration.toDouble()));
      }
      if (reel.segs.isEmpty) throw 'No usable clips found';
      if (mounted && reel.fallback) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Offline idea used (AI unavailable). Check your key or internet.')));
      if (!mounted) return;
      await Navigator.push(context, MaterialPageRoute(builder: (_) => Editor(reel, all)));
    } catch (e) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e'))); }
    if (mounted) setState(() { busy = false; status = ''; });
  }
  @override Widget build(BuildContext context) => Scaffold(body: SafeArea(child: ListView(padding: const EdgeInsets.all(20), children: [
    const SizedBox(height: 20), const Text('Aum the Instagramer', style: TextStyle(fontSize: 30, fontWeight: FontWeight.w800)),
    const Text('Your AI reel director'), const SizedBox(height: 24),
    Wrap(spacing: 8, children: [for (final n in ['Mixed', 'Gym', 'Lifestyle', 'Travel', 'Fashion', 'Motivation', 'Comedy']) ChoiceChip(label: Text(n), selected: niche == n, onSelected: (_) => setState(() => niche = n))]), const SizedBox(height: 12),
    TextField(controller: topic, decoration: const InputDecoration(labelText: 'Topic (empty = surprise me)', border: OutlineInputBorder())), const SizedBox(height: 12),
    TextField(controller: link, decoration: const InputDecoration(labelText: 'Reference reel link (optional)', border: OutlineInputBorder())), const SizedBox(height: 12),
    TextField(controller: key, obscureText: true, decoration: const InputDecoration(labelText: 'Gemini API key', border: OutlineInputBorder())), const SizedBox(height: 20),
    FilledButton(onPressed: busy ? null : go, child: Padding(padding: const EdgeInsets.all(14), child: Text(busy ? status : 'Make my reel'))),
  ])));
}
