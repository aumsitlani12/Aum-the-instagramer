import 'dart:typed_data';
class Seg {
  String path, caption, grade; double start, dur, speed; bool reverse, capBottom; Uint8List? thumb;
  Seg(this.path, {this.caption = '', this.grade = 'punch', this.start = 0, this.dur = 1.5, this.speed = 1, this.reverse = false, this.capBottom = false});
  Seg copy() => Seg(path, caption: caption, grade: grade, start: start, dur: dur, speed: speed, reverse: reverse, capBottom: capBottom)..thumb = thumb;
}
class Reel {
  String title, style, hook, grade; double pace; List<String> captions; List<Seg> segs = [];
  Reel(this.title, this.style, this.hook, this.grade, this.pace, this.captions);
  factory Reel.fromJson(Map j) => Reel(j['title'], j['style'], j['hook'], j['grade'] ?? 'punch', (j['pace'] as num).toDouble().clamp(0.8, 2.5), List<String>.from(j['captions']));
}
