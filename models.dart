import 'dart:math';
import 'dart:typed_data';
class Seg {
  String path, caption, grade; double start, dur, speed, maxDur; bool reverse, capBottom; Uint8List? thumb; int rot = 0; bool? hasAudio; double? fx; String? pos;
  Seg(this.path, {this.caption = '', this.grade = 'natural', this.start = 0, this.dur = 2.5, this.speed = 1, this.maxDur = 20, this.reverse = false, this.capBottom = false});
  double get maxStart => maxDur - 0.5 < 0.1 ? 0.1 : maxDur - 0.5;
  Seg copy() => Seg(path, caption: caption, grade: grade, start: start, dur: dur, speed: speed, maxDur: maxDur, reverse: reverse, capBottom: capBottom)..thumb = thumb..rot = rot..hasAudio = hasAudio..fx = fx..pos = pos;
}
class Reel {
  String title, style, hook, grade, capStyle, accent, post; double pace; List<String> captions, tags;
  List<Seg> segs = []; String? music, voice; bool grain = false, fallback = false, voiceOn = true, orig = false; double voiceSecs = 0;
  String mode = 'statement', font = 'serif', capPos = 'mid', musicIdea = ''; List<String> statement = []; int clips = 4;
  Reel(this.title, this.style, this.hook, this.grade, this.capStyle, this.accent, this.post, this.pace, this.captions, this.tags);
  factory Reel.fromJson(Map j) {
    String s(String k, String d) => (j[k] ?? d).toString();
    List<String> l(String k) => List<String>.from((j[k] ?? []).map((e) => e.toString()));
    final caps = l('captions'), st = l('statement'); final g = s('grade', 'natural'), c = s('capStyle', 'soft'), a = s('accent', '').replaceAll('#', '');
    final r = Reel(s('title', 'My Reel'), s('style', 'calm story'), st.isNotEmpty ? st.first : (caps.isNotEmpty ? caps.first : 'be picky'),
      ['natural', 'punch', 'cinematic', 'moody', 'warm'].contains(g) ? g : 'natural', ['soft', 'yellow', 'pop', 'box', 'neon', 'gold'].contains(c) ? c : 'soft',
      RegExp(r'^[0-9a-fA-F]{6}$').hasMatch(a) ? a : 'FFE23B', s('post', ''), ((j['pace'] ?? 2.5) as num).toDouble().clamp(0.5, 12.0), caps, l('tags'));
    r.mode = (s('mode', 'statement') == 'story' && caps.length >= 2) ? 'story' : 'statement';
    r.statement = st.isNotEmpty ? st.take(3).toList() : [caps.isNotEmpty ? caps.first : 'be picky. everything you want, exists.'];
    r.font = s('font', 'serif') == 'sans' ? 'sans' : 'serif';
    r.capPos = ['mid', 'top', 'low'].contains(s('capPos', 'mid')) ? s('capPos', 'mid') : 'mid';
    r.clips = ((j['clips'] ?? 4) as num).toInt().clamp(1, 30); r.musicIdea = s('music', '');
    return r;
  }
  static Reel offline(String t) {
    const ideas = [['be picky.', 'everything you want, exists.'], ['being liked by everyone is a clowns job btw'], ['the less you care, the more you...', 'live.'],
      ['if you see me typing for too long just give me time because im either trying to find an emoji or fighting autocorrect'], ['do it.', 'they gonna judge you anyway.'], ['soft life is a decision, not a salary'], ['nobody is coming to save you', 'so build the life you want']];
    final r = Reel('My Reel', 'calm statement', 'text', 'natural', 'soft', 'FFE23B', '${t.isEmpty ? "Standards, not luck" : t}.', 2.5, [], ['reels', 'mindset', 'fyp']);
    r.statement = ideas[Random().nextInt(ideas.length)]; r.title = r.statement.first; r.fallback = true; return r;
  }
}
