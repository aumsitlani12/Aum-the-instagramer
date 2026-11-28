import 'dart:convert';
import 'package:http/http.dart' as http;
import 'models.dart';
class Gemini {
  final String key; Gemini(this.key);
  static const model = 'gemini-2.5-flash';
  Future<Reel> concept(String topic, String link, List<String> past, int clips) async {
    final prompt = 'You are a Gen Z Instagram reel director. Topic: ${topic.isEmpty ? "surprise me with a fresh idea" : topic}. '
        '${link.isEmpty ? "" : "Reference reel link (use only as idea inspiration, you cannot watch it): $link. "}'
        'Never repeat these past styles: ${past.join(", ")}. I have $clips clips of myself. '
        'Return JSON only: {"title":str,"style":"3 words","hook":str,"grade":"punch|cinematic|moody|warm","pace":seconds per clip 0.8-2.5,"captions":[6-8 punchy lines, max 6 words each, first is the hook]}';
    final r = await http.post(
      Uri.parse('https://generativelanguage.googleapis.com/v1beta/models/$model:generateContent?key=$key'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({'contents': [{'parts': [{'text': prompt}]}], 'generationConfig': {'responseMimeType': 'application/json', 'temperature': 1.1}}));
    if (r.statusCode != 200) throw 'Gemini error ${r.statusCode}: check your API key';
    final t = jsonDecode(r.body)['candidates'][0]['content']['parts'][0]['text'];
    return Reel.fromJson(jsonDecode(t));
  }
}
