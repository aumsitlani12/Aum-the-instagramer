import 'dart:typed_data';
class Seg {
  String path, caption, grade; double start, dur, speed, maxDur; bool reverse, capBottom; Uint8List? thumb;
  Seg(this.path, {this.caption = '', this.grade = 'punch', this.start = 0, this.dur = 1.5, this.speed = 1, this.maxDur = 20, this.reverse = false, this.capBottom = false});
  double get maxStart => maxDur - 0.5 < 0.1 ? 0.1 : maxDur - 0.5;
  Seg copy() => Seg(path, caption: caption, grade: grade, start: start, dur: dur, speed: speed, maxDur: maxDur, reverse: reverse, capBottom: capBottom)..thumb = thumb;
}
class Reel {
  String title, style, hook, grade, capStyle, accent, post; double pace; List<String> captions, tags;
  List<Seg> segs = []; String? music; bool grain = true, fallback = false;
  Reel(this.title, this.style, this.hook, this.grade, this.capStyle, this.accent, this.post, this.pace, this.captions, this.tags);
  factory Reel.fromJson(Map j) {
    String s(String k, String d) => (j[k] ?? d).toString();
    final caps = List<String>.from((j['captions'] ?? []).map((e) => e.toString()));
    if (caps.length < 3) caps.addAll(['Watch this', 'Wait for it', 'Level up']);
    final g = s('grade', ''), c = s('capStyle', ''), a = s('accent', '').replaceAll('#', '');
    return Reel(s('title', 'My Reel'), s('style', 'fresh vibe'), s('hook', caps.first), ['punch', 'cinematic', 'moody', 'warm'].contains(g) ? g : 'punch',
      ['pop', 'box', 'neon', 'gold'].contains(c) ? c : 'pop', RegExp(r'^[0-9a-fA-F]{6}$').hasMatch(a) ? a : 'FFD400', s('post', ''),
      ((j['pace'] ?? 1.5) as num).toDouble().clamp(0.8, 2.5), caps, List<String>.from((j['tags'] ?? []).map((e) => e.toString())));
  }
  static Reel offline(String t) => Reel('Level Up', 'bold energy', 'No excuses', 'punch', 'pop', 'FFD400', '${t.isEmpty ? "Your journey" : t}. Keep going.', 1.3,
    ['Nobody is coming to save you', 'So save yourself', 'One more rep', 'Then one more', 'Future you says thanks', 'Follow for the grind'], ['reels', 'motivation', 'fyp'])..fallback = true;
}
