import 'dart:convert';
import 'dart:io';
import 'package:path_provider/path_provider.dart';
import 'package:http/http.dart' as http;
import 'models.dart';
class Gemini {
  final String key; Gemini(this.key);
  Future<Reel> concept(String topic, String link, List<String> past, int clips) async {
    if (key.isEmpty) return Reel.offline(topic);
    final prompt = 'You are the creative director for a Gen Z Instagram creator. Brief: ${topic.trim().isEmpty ? "surprise me with a fresh idea" : topic}. '
        '${link.isEmpty ? "" : "Reference reel link (inspiration only, you cannot watch it): $link. "}'
        'Never repeat these past styles: ${past.join(", ")}. I have $clips clips of myself. '
        'COPY THIS TASTE (learned from his best reels, one hit 1M views): the TEXT is the star, clips are calm aesthetic backdrops, few clips (3-6), natural color, no loud effects. Formats: '
        '(1) relatable: one long relatable paragraph (15-40 words, lowercase casual ok) over the whole reel, like "if you see me typing for too long just give me time because im either trying to find an emoji or fighting autocorrect"; '
        '(2) reality check: short bold lines like "Be picky. Everything you want, exists." / "being liked by everyone is a clowns job btw" / "the less you care, the more you..."; '
        '(3) dialogue skit: caption changes each clip as quoted lines like "Table for two?" then "Just one."; (4) quiet aesthetic: tiny line like "Food is my therapy". '
        'Tone: self-aware, introspective, lowkey funny, never cringe or preachy. '
        'Return JSON only: {"title":str,"style":"3 words","mode":"statement|story","statement":[1-3 text parts shown in order across the whole reel, used when mode is statement],'
        '"captions":[one line per clip, used when mode is story],"font":"serif|sans","capStyle":"soft|yellow|pop|box","capPos":"mid|top|low","grade":"natural|cinematic|moody|warm|punch",'
        '"clips":3-6,"pace":seconds per clip 1.8-4,"accent":"6-digit hex","post":"short Instagram caption","tags":[8 hashtags without #],'
        '"music":"the ideal song mood plus 3 song-type ideas to search in Instagram audio"}';
    for (final m in ['gemini-2.5-flash', 'gemini-2.0-flash']) {
      for (var t = 0; t < 2; t++) {
        try {
          final r = await http.post(Uri.parse('https://generativelanguage.googleapis.com/v1beta/models/$m:generateContent?key=$key'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({'contents': [{'parts': [{'text': prompt}]}], 'generationConfig': {'responseMimeType': 'application/json', 'temperature': 1.1}})).timeout(const Duration(seconds: 25));
          if (r.statusCode == 200) {
            final txt = jsonDecode(r.body)['candidates'][0]['content']['parts'][0]['text'].toString().replaceAll(RegExp(r'```json|```'), '').trim();
            return Reel.fromJson(jsonDecode(txt));
          }
        } catch (_) {}
      }
    }
    return Reel.offline(topic);
  }
  Future<void> speak(Reel r) async {
    if (key.isEmpty) return;
    final text = 'Say this in a confident, cinematic, energetic voice with short pauses: ${(r.mode == 'story' ? r.captions : r.statement).join(". ")}';
    for (final m in ['gemini-2.5-flash-preview-tts', 'gemini-2.5-flash-tts']) {
      try {
        final res = await http.post(Uri.parse('https://generativelanguage.googleapis.com/v1beta/models/$m:generateContent?key=$key'),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({'contents': [{'parts': [{'text': text}]}], 'generationConfig': {'responseModalities': ['AUDIO'], 'speechConfig': {'voiceConfig': {'prebuiltVoiceConfig': {'voiceName': 'Kore'}}}}})).timeout(const Duration(seconds: 45));
        if (res.statusCode == 200) {
          final bytes = base64Decode(jsonDecode(res.body)['candidates'][0]['content']['parts'][0]['inlineData']['data']);
          final f = File('${(await getTemporaryDirectory()).path}/voice_${DateTime.now().millisecondsSinceEpoch}.pcm');
          await f.writeAsBytes(bytes); r.voice = f.path; r.voiceSecs = bytes.length / 48000.0; return;
        }
      } catch (_) {}
    }
  }
}
