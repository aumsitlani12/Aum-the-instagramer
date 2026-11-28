import 'dart:io';
import 'package:flutter/material.dart';
import 'editor.dart';
import 'models.dart';
import 'store.dart';
class ProjectsPage extends StatefulWidget { const ProjectsPage({super.key}); @override State<ProjectsPage> createState() => _P(); }
class _P extends State<ProjectsPage> {
  List<Reel> items = []; Map<String, String> thumbs = {}; bool loading = true;
  @override void initState() { super.initState(); load(); }
  Future<void> load() async {
    final l = await Store.list(); final t = <String, String>{};
    for (final r in l) { t[r.id] = await Store.thumb(r.id); }
    if (mounted) setState(() { items = l; thumbs = t; loading = false; });
  }
  @override Widget build(BuildContext c) => Scaffold(appBar: AppBar(title: const Text('My projects')),
    body: loading ? const Center(child: CircularProgressIndicator()) : items.isEmpty ? const Center(child: Padding(padding: EdgeInsets.all(24), child: Text('No projects yet. Every reel you make is saved here as a draft, exported or not.'))) :
    ListView(children: [for (final r in items) Dismissible(key: ValueKey(r.id), direction: DismissDirection.endToStart,
      background: Container(color: Colors.red, alignment: Alignment.centerRight, padding: const EdgeInsets.only(right: 20), child: const Icon(Icons.delete)),
      onDismissed: (_) { Store.delete(r.id); items.remove(r); },
      child: ListTile(
        leading: File(thumbs[r.id] ?? '').existsSync() ? ClipRRect(borderRadius: BorderRadius.circular(6), child: Image.file(File(thumbs[r.id]!), width: 44, height: 64, fit: BoxFit.cover)) : const Icon(Icons.movie, size: 40),
        title: Text(r.title), subtitle: Text('${r.segs.length} clips  |  ${r.exported == null ? "Draft" : "Exported"}  |  ${DateTime.fromMillisecondsSinceEpoch(r.updated).toString().substring(0, 16)}'),
        onTap: () async { await Navigator.push(c, MaterialPageRoute(builder: (_) => Editor(r, const []))); load(); }))]));
}
