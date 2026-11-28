import 'dart:convert';
import 'package:http/http.dart' as http;
import 'models.dart';
class Gemini {
  final String key; Gemini(this.key);
  Future<Reel> concept(String topic, String link, List<String> past, int clips) async {
    if (key.isEmpty) return Reel.offline(topic);
    final prompt = 'You are an elite Gen Z Instagram reel director and caption writer. Brief: ${topic.trim().isEmpty ? "surprise me with a fresh idea" : topic}. '
        '${link.isEmpty ? "" : "Reference reel link (inspiration only, you cannot watch it): $link. "}'
        'Never repeat these past styles: ${past.join(", ")}. I have $clips clips of myself. Make a scroll-stopping, emotional or witty reel with a strong hook and a payoff last line. '
        'Return JSON only: {"title":str,"style":"3 words","hook":str,"grade":"punch|cinematic|moody|warm","capStyle":"pop|box|neon|gold","accent":"6-digit hex color matching the mood",'
        '"pace":seconds per clip 0.8-2.5,"captions":[6-8 punchy lines max 6 words, first is the hook, last is the payoff],"post":"Instagram caption with 1 emoji","tags":[8 hashtags without #]}';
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
}
