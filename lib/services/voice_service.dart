import 'dart:async';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_tts/flutter_tts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:speech_to_text/speech_to_text.dart' as stt;

/// Голос: распознавание речи (микрофон) и озвучка ответов (TTS) — бесплатно, на устройстве.
class VoiceService {
  final stt.SpeechToText _stt = stt.SpeechToText();
  final FlutterTts _tts = FlutterTts();
  bool _sttReady = false;
  bool _ttsReady = false;
  bool speaking = false;
  String? voiceName;
  Completer<void>? _speakDone;

  bool get listening => _stt.isListening;

  Future<bool> initStt() async {
    if (_sttReady) return true;
    try {
      _sttReady = await _stt.initialize(onError: (_) {}, onStatus: (_) {});
    } catch (_) {
      _sttReady = false;
    }
    return _sttReady;
  }

  Future<void> listen({
    required void Function(String text, bool isFinal) onResult,
    void Function()? onDone,
  }) async {
    if (!await initStt()) throw Exception('Нет доступа к микрофону или распознаванию речи');
    await _stt.listen(
      onResult: (r) {
        onResult(r.recognizedWords, r.finalResult);
        if (r.finalResult) onDone?.call();
      },
      localeId: 'ru_RU',
      listenFor: const Duration(seconds: 60),
      pauseFor: const Duration(seconds: 3),
      listenOptions: stt.SpeechListenOptions(partialResults: true, cancelOnError: true),
    );
  }

  Future<void> stopListening() async {
    try {
      await _stt.stop();
    } catch (_) {}
  }

  Future<void> _initTts() async {
    if (_ttsReady) return;
    _ttsReady = true;
    await _tts.setLanguage('ru-RU');
    await _tts.setSpeechRate(0.5);
    await _tts.setPitch(0.92);
    await _tts.awaitSpeakCompletion(false);
    _tts.setCompletionHandler(_finish);
    _tts.setCancelHandler(_finish);
    _tts.setErrorHandler((_) => _finish());
    final prefs = await SharedPreferences.getInstance();
    voiceName = prefs.getString('vk_voice');
    if (voiceName == null) {
      final list = await ruVoices();
      // мужской голос Google TTS обычно содержит "rud" / "male"
      Map<String, String>? pick;
      for (final v in list) {
        final n = (v['name'] ?? '').toLowerCase();
        if (n.contains('rud') || n.contains('male') && !n.contains('female')) {
          pick = v;
          break;
        }
      }
      if (pick != null) voiceName = pick['name'];
    }
    if (voiceName != null) {
      await _tts.setVoice({'name': voiceName!, 'locale': 'ru-RU'});
    }
  }

  void _finish() {
    speaking = false;
    final c = _speakDone;
    if (c != null && !c.isCompleted) c.complete();
  }

  Future<List<Map<String, String>>> ruVoices() async {
    try {
      final v = await _tts.getVoices;
      if (v is! List) return [];
      return [
        for (final e in v)
          if (e is Map && (e['locale'] ?? '').toString().toLowerCase().startsWith('ru'))
            {'name': e['name'].toString(), 'locale': e['locale'].toString()}
      ];
    } catch (_) {
      return [];
    }
  }

  Future<void> setVoice(String name) async {
    voiceName = name;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('vk_voice', name);
    await _tts.setVoice({'name': name, 'locale': 'ru-RU'});
  }

  /// Читает вслух и завершается, когда озвучка закончилась.
  Future<void> speak(String text) async {
    final clean = plain(text);
    if (clean.isEmpty) return;
    await _initTts();
    await stopSpeaking();
    speaking = true;
    _speakDone = Completer<void>();
    await _tts.speak(clean);
    await _speakDone!.future.timeout(const Duration(minutes: 3), onTimeout: _finish);
  }

  Future<void> stopSpeaking() async {
    if (speaking) {
      try {
        await _tts.stop();
      } catch (_) {}
      _finish();
    }
  }

  /// Убираем markdown, код и ссылки перед озвучкой
  static String plain(String md) {
    var s = md;
    s = s.replaceAll(RegExp(r'```[\s\S]*?```'), ' (код показан на экране) ');
    s = s.replaceAll(RegExp(r'`([^`]*)`'), r'$1');
    s = s.replaceAll(RegExp(r'!\[[^\]]*\]\([^)]*\)'), '');
    s = s.replaceAll(RegExp(r'\[([^\]]+)\]\([^)]*\)'), r'$1');
    s = s.replaceAll(RegExp(r'https?://\S+'), '');
    s = s.replaceAll(RegExp(r'[#*_>|~]+'), ' ');
    s = s.replaceAll(RegExp(r'^\s*[-•]\s+', multiLine: true), '');
    s = s.replaceAll(RegExp(r'\s+'), ' ');
    return s.trim();
  }

  Future<void> dispose() async {
    await stopListening();
    await stopSpeaking();
  }

  static bool get supported => !kIsWeb;
}
