import 'dart:math';
import 'dart:typed_data';
import 'package:http/http.dart' as http;

/// Генерация изображений без ключей через Pollinations (бесплатно).
class ImageGen {
  static final _triggers = RegExp(
    r'^\s*(/img|/image|нарисуй|сгенерируй (изображение|картинку|фото|арт)|создай (изображение|картинку|арт)|сделай (картинку|изображение|арт)|generate image|draw)\b',
    caseSensitive: false,
  );

  static bool isImageRequest(String t) => _triggers.hasMatch(t);

  static String extractPrompt(String t) => t
      .replaceFirst(_triggers, '')
      .replaceFirst(RegExp(r'^[\s:,\-]+'), '')
      .replaceFirst(RegExp(r'^(мне|пожалуйста)\s+', caseSensitive: false), '')
      .trim();

  static String buildUrl(String englishPrompt, {int w = 1024, int h = 1024, int? seed}) {
    final s = seed ?? Random().nextInt(1 << 30);
    final p = Uri.encodeComponent(englishPrompt);
    return 'https://image.pollinations.ai/prompt/$p?width=$w&height=$h&seed=$s&nologo=true&model=flux';
  }

  static Future<Uint8List> download(String url) async {
    final r = await http.get(Uri.parse(url)).timeout(const Duration(seconds: 120));
    if (r.statusCode != 200) throw Exception('Не удалось получить изображение (HTTP ${r.statusCode})');
    return r.bodyBytes;
  }
}
