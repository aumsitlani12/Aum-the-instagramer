import 'dart:math';
import 'dart:typed_data';
class Seg {
  String path, caption, grade; double start, dur, speed, maxDur, bri, con, sat, zoom; bool reverse, capBottom, flip;
  Uint8List? thumb; int rot = 0; bool? hasAudio; double? fx; String? pos;
  Seg(this.path, {this.caption = '', this.grade = 'natural', this.start = 0, this.dur = 2.5, this.speed = 1, this.maxDur = 20, this.reverse = false, this.capBottom = false, this.bri = 0, this.con = 1, this.sat = 1, this.zoom = 1, this.flip = false});
  double get maxStart => maxDur - 0.5 < 0.1 ? 0.1 : maxDur - 0.5;
  Seg copy() => Seg.load(toMap())..thumb = thumb;
  Map<String, dynamic> toMap() => {'path': path, 'caption': caption, 'grade': grade, 'start': start, 'dur': dur, 'speed': speed, 'maxDur': maxDur, 'bri': bri, 'con': con, 'sat': sat, 'zoom': zoom, 'rev': reverse, 'flip': flip, 'rot': rot, 'fx': fx, 'pos': pos};
  factory Seg.load(Map m) {
    double d(String k, double def) => ((m[k] ?? def) as num).toDouble();
    final s = Seg((m['path'] ?? '').toString(), caption: (m['caption'] ?? '').toString(), grade: (m['grade'] ?? 'natural').toString(), start: d('start', 0), dur: d('dur', 2.5), speed: d('speed', 1),
      maxDur: d('maxDur', 20), reverse: m['rev'] == true, flip: m['flip'] == true, bri: d('bri', 0), con: d('con', 1), sat: d('sat', 1), zoom: d('zoom', 1));
    s.rot = ((m['rot'] ?? 0) as num).toInt(); s.fx = m['fx'] == null ? null : (m['fx'] as num).toDouble(); s.pos = m['pos']?.toString(); return s;
  }
}
class Reel {
  String id = '', title, style, hook, grade, capStyle, accent, post; double pace; List<String> captions, tags;
  List<Seg> segs = []; String? music, voice, exported; bool grain = false, fallback = false, voiceOn = true, orig = false; double voiceSecs = 0; int updated = 0;
  String mode = 'statement', font = 'serif', capPos = 'mid', musicIdea = ''; List<String> statement = []; int clips = 4;
  // text style (defaults = clean, simple, professional)
  String tfont = 'poppins-medium', tcolor = 'FFFFFF'; double tsize = 40, twidth = 0.8; double? tx, ty; bool tshadow = true, toutline = false, tbox = false, tupper = false;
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
  Map<String, dynamic> toMap() => {'id': id, 'title': title, 'style': style, 'hook': hook, 'grade': grade, 'capStyle': capStyle, 'accent': accent, 'post': post, 'pace': pace, 'captions': captions, 'tags': tags,
    'segs': [for (final s in segs) s.toMap()], 'music': music, 'exported': exported, 'grain': grain, 'orig': orig, 'voice': voice, 'voiceOn': voiceOn, 'voiceSecs': voiceSecs, 'updated': updated, 'mode': mode, 'capPos': capPos,
    'musicIdea': musicIdea, 'statement': statement, 'clips': clips, 'tfont': tfont, 'tcolor': tcolor, 'tsize': tsize, 'twidth': twidth, 'tx': tx, 'ty': ty, 'tshadow': tshadow, 'toutline': toutline, 'tbox': tbox, 'tupper': tupper};
  static Reel load(Map m) {
    List<String> l(String k) => List<String>.from((m[k] ?? []).map((e) => e.toString()));
    double d(String k, double def) => ((m[k] ?? def) as num).toDouble();
    final r = Reel((m['title'] ?? 'Reel').toString(), (m['style'] ?? '').toString(), (m['hook'] ?? '').toString(), (m['grade'] ?? 'natural').toString(), (m['capStyle'] ?? 'soft').toString(), (m['accent'] ?? 'FFE23B').toString(),
      (m['post'] ?? '').toString(), d('pace', 2.5), l('captions'), l('tags'));
    r.id = (m['id'] ?? '').toString(); r.segs = [for (final s in (m['segs'] ?? [])) Seg.load(s as Map)]; r.music = m['music']?.toString(); r.exported = m['exported']?.toString();
    r.grain = m['grain'] == true; r.orig = m['orig'] == true; r.voice = m['voice']?.toString(); r.voiceOn = m['voiceOn'] != false; r.voiceSecs = d('voiceSecs', 0); r.updated = ((m['updated'] ?? 0) as num).toInt();
    r.mode = (m['mode'] ?? 'statement').toString(); r.capPos = (m['capPos'] ?? 'mid').toString(); r.musicIdea = (m['musicIdea'] ?? '').toString(); r.statement = l('statement'); r.clips = ((m['clips'] ?? 4) as num).toInt();
    r.tfont = (m['tfont'] ?? 'poppins-medium').toString(); r.tcolor = (m['tcolor'] ?? 'FFFFFF').toString(); r.tsize = d('tsize', 40); r.twidth = d('twidth', 0.8);
    r.tx = m['tx'] == null ? null : (m['tx'] as num).toDouble(); r.ty = m['ty'] == null ? null : (m['ty'] as num).toDouble();
    r.tshadow = m['tshadow'] != false; r.toutline = m['toutline'] == true; r.tbox = m['tbox'] == true; r.tupper = m['tupper'] == true; return r;
  }
}
