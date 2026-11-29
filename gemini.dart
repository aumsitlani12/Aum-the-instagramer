import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:path_provider/path_provider.dart';
import 'package:http/http.dart' as http;
import 'models.dart';
class Gemini {
  final String key; Gemini(this.key);
  static final _rnd = Random();
  static const _angles = {
    'Gym': ['training when motivation is gone', 'progress photos vs the mirror', 'rest day guilt', 'the first week back', 'lifting alone vs with friends', 'being sore the next day', 'discipline over mood', 'comparing your body to others', 'early morning workouts', 'small personal records', 'consistency over intensity', 'gym fear of being watched'],
    'Lifestyle': ['slow mornings', 'being a homebody', 'social battery', 'friends who grow apart', 'enjoying things without posting', 'late night thoughts', 'cleaning as therapy', 'being the planner of the group', 'the comfort of routines', 'quiet weekends', 'phone addiction', 'starting over in a new city'],
    'Travel': ['the first night in a new city', 'solo trips', 'travel plans vs reality', 'getting lost on purpose', 'airport feelings', 'missing home while away', 'street food memories', 'photos that cannot capture the view', 'coming back changed', 'road trip conversations', 'packing too much', 'places that feel like a pause'],
    'Fashion': ['dressing for yourself', 'the outfit that changed the mood', 'thrifting finds', 'too many clothes nothing to wear', 'confidence in a good fit', 'old clothes with memories', 'trends vs personal style', 'getting ready ritual', 'dressing up for no reason', 'the jacket you never take off', 'colors and moods', 'comfort over impressing'],
    'Motivation': ['starting before you feel ready', 'slow progress', 'comeback after failing', 'ambition and rest', 'self belief', 'doing it scared', 'patience', 'proving yourself to nobody', 'discipline', 'quiet growth', 'learning from regret', 'small wins'],
    'Comedy': ['overthinking a text', 'procrastination', 'fake confidence', 'adulting', 'group chat chaos', 'plans that never happen', 'sleep schedule', 'phone battery anxiety', 'ordering food again', 'pretending to be busy', 'awkward small talk', 'the 3am random memory'],
  };
  static const _mixed = ['growing apart', 'self worth', 'late night thoughts', 'money habits', 'first impressions', 'overthinking', 'family expectations', 'being underestimated', 'learning from failure', 'saying no', 'nostalgia', 'healing', 'confidence', 'comparison on social media', 'attention span', 'boundaries', 'small wins', 'fear of missing out', 'growth in silence', 'habits', 'regrets', 'kindness', 'ambition', 'digital detox', 'friendship', 'career doubts', 'college life', 'mornings vs nights', 'patience', 'quiet confidence'];
  static const _formats = ['a relatable paragraph of 15 to 35 words', 'a one line reality check', 'a two part twist (setup, then punchline)', 'a mini skit told in quoted lines, one per clip', 'a quiet one liner', 'a confession', 'a fake rule of life', 'three short lines that build'];
  static const _tones = ['lowkey funny', 'introspective', 'self roasting', 'calm and wise', 'dry sarcasm', 'wholesome', 'blunt and honest', 'playful'];
  static const _banned = ['be picky', 'everything you want exists', 'clowns job', 'typing for too long', 'autocorrect', 'they gonna judge', 'let them', 'would you date someone like you', 'food is my therapy', 'the less you care', 'nobody is coming to save you', 'staring into space', 'brain rendering scenarios'];
  Future<Reel> concept(String niche, String topic, String link, List<String> past, int clips, List<String> avoid, {String extra = ''}) async {
    if (key.isEmpty) return Reel.offline(topic, avoid);
    final pool = _angles[niche] ?? _mixed; final angle = pool[_rnd.nextInt(pool.length)], fmt = _formats[_rnd.nextInt(_formats.length)], tone = _tones[_rnd.nextInt(_tones.length)];
    final prompt = 'You are the creative director for a Gen Z Instagram creator. Create ONE brand new reel concept, different from anything before. Niche: $niche. '
        '${topic.trim().isEmpty ? "Use this angle: $angle." : "The creator wants this topic: ${topic.trim()}."} Text format: $fmt. Tone: $tone. '
        '${link.isEmpty ? "" : "Reference link (inspiration only): $link. "}'
        'STYLE: the on-screen text is the star, the clips are calm backdrops, natural color, no loud effects. Self aware, specific, never cringe or preachy. Casual lowercase is fine. Use as many clips as the idea needs (1 to 30). '
        '${extra.trim().isEmpty ? "" : "Extra instructions from the creator (follow them): ${extra.trim()}. "}FRESHNESS: invent original, specific lines with a surprising angle. NEVER reuse or paraphrase any of these earlier lines: ${(avoid.take(40).toList() + _banned).join(" || ")}. Past styles to avoid: ${past.join(", ")}. I have $clips clips of myself. '
        'Return JSON only: {"title":str,"style":"3 words","mode":"statement|story","statement":[1-3 text parts shown in order across the whole reel, used when mode is statement],'
        '"captions":[one line per clip, used when mode is story],"capPos":"mid|top|low","grade":"natural|cinematic|moody|warm|punch",'
        '"clips":how many clips this reel needs: 1 for a single held shot, 8-25 for a fast montage or skit, any number from 1 to 30,"pace":seconds per clip 0.6-12 to suit the format,"accent":"6-digit hex","post":"short Instagram caption","tags":[8 hashtags without #],'
        '"music":"the ideal song mood plus 3 song-type ideas to search in Instagram audio"}';
    final j = await Ai.json([{'text': prompt}], key, temp: 1.25);
    if (j is Map) { try { return Reel.fromJson(j); } catch (_) { Ai.lastError = 'bad reply format'; } }
    return Reel.offline(topic, avoid);
  }
  Future<void> speak(Reel r) async {
    if (key.isEmpty) return;
    final text = 'Say this in a confident, cinematic, energetic voice with short pauses: ${(r.mode == 'story' ? r.captions : r.statement).join(". ")}';
    for (final m in ['gemini-2.5-flash-preview-tts', 'gemini-3.1-flash-tts-preview']) {
      try {
        final res = await http.post(Uri.parse('https://generativelanguage.googleapis.com/v1beta/models/$m:generateContent?key=$key'),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({'contents': [{'parts': [{'text': text}]}], 'generationConfig': {'responseModalities': ['AUDIO'], 'speechConfig': {'voiceConfig': {'prebuiltVoiceConfig': {'voiceName': 'Kore'}}}}})).timeout(const Duration(seconds: 30));
        if (res.statusCode == 200) {
          final bytes = base64Decode(jsonDecode(res.body)['candidates'][0]['content']['parts'][0]['inlineData']['data']);
          final f = File('${(await getTemporaryDirectory()).path}/voice_${DateTime.now().millisecondsSinceEpoch}.pcm');
          await f.writeAsBytes(bytes); r.voice = f.path; r.voiceSecs = bytes.length / 48000.0; return;
        }
      } catch (_) {}
    }
  }
}

class Ai {
  static String lastError = '';
  // Several models are tried in turn: each has its own free quota, and old ones get retired.
  static const models = ['gemini-3.5-flash', 'gemini-3.5-flash-lite', 'gemini-3.6-flash', 'gemini-2.5-flash', 'gemini-2.5-flash-lite'];
  static Future<dynamic> json(List<Map> parts, String key, {double temp = 1.0}) async {
    lastError = '';
    if (key.isEmpty) { lastError = 'no API key'; return null; }
    for (final m in models) {
      try {
        final r = await http.post(Uri.parse('https://generativelanguage.googleapis.com/v1beta/models/$m:generateContent?key=$key'),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({'contents': [{'parts': parts}], 'generationConfig': {'responseMimeType': 'application/json', 'temperature': temp}})).timeout(const Duration(seconds: 30));
        if (r.statusCode == 200) {
          final t = jsonDecode(r.body)['candidates'][0]['content']['parts'][0]['text'].toString().replaceAll(RegExp(r'```json|```'), '').trim();
          return jsonDecode(t);
        }
        if (r.statusCode == 400 && r.body.contains('API key')) { lastError = 'API key not valid'; return null; }
        lastError = '$m error ${r.statusCode}';
      } catch (_) { lastError = '$m: no internet or bad reply'; }
    }
    return null;
  }
}
