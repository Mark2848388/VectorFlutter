// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../main.dart';
import '../../services/cloud_client.dart' show CancelledException;
import '../../services/voice_service.dart';
import '../theme/vektor_theme.dart';

enum _VState { idle, listening, thinking, speaking }

/// Отдельный голосовой режим: слушаю → думаю → отвечаю голосом → снова слушаю.
class VoiceScreen extends StatefulWidget {
  const VoiceScreen({super.key});

  @override
  State<VoiceScreen> createState() => _VoiceScreenState();
}

class _VoiceScreenState extends State<VoiceScreen> with SingleTickerProviderStateMixin {
  late final AnimationController _pulse;
  _VState _state = _VState.idle;
  String _heard = '';
  String _answer = '';
  String? _error;
  bool _active = true;
  late final VoiceService _voice;

  @override
  void initState() {
    super.initState();
    _voice = context.read<VektorController>().voice;
    _pulse = AnimationController(vsync: this, duration: const Duration(milliseconds: 1400))
      ..repeat(reverse: true);
    WidgetsBinding.instance.addPostFrameCallback((_) => _listen());
  }

  @override
  void dispose() {
    _active = false;
    _pulse.dispose();
    _voice.stopListening();
    _voice.stopSpeaking();
    super.dispose();
  }

  Future<void> _listen() async {
    if (!_active || !mounted) return;
    final ctrl = context.read<VektorController>();
    await ctrl.voice.stopSpeaking();
    setState(() {
      _state = _VState.listening;
      _heard = '';
      _error = null;
    });
    var finished = false;
    try {
      await ctrl.voice.listen(
        onResult: (text, isFinal) {
          if (!mounted) return;
          setState(() => _heard = text);
        },
        onDone: () {
          if (finished) return;
          finished = true;
          _process();
        },
      );
    } catch (e) {
      if (mounted) setState(() {
        _state = _VState.idle;
        _error = '$e';
      });
    }
  }

  Future<void> _process() async {
    if (!_active || !mounted) return;
    final text = _heard.trim();
    if (text.isEmpty) {
      _listen();
      return;
    }
    final ctrl = context.read<VektorController>();
    setState(() => _state = _VState.thinking);
    try {
      final reply = await ctrl.sendRaw(text, modeOverride: 'voice');
      if (!_active || !mounted) return;
      setState(() {
        _answer = reply.content;
        _state = _VState.speaking;
      });
      await ctrl.voice.speak(reply.content);
      if (_active && mounted) _listen();
    } on CancelledException {
      // отмена
    } catch (e) {
      if (mounted) setState(() {
        _state = _VState.idle;
        _error = 'Не получилось ответить. Проверь интернет и попробуй снова.';
      });
    }
  }

  Future<void> _pickVoice() async {
    final ctrl = context.read<VektorController>();
    final voices = await ctrl.voice.ruVoices();
    if (!mounted) return;
    if (voices.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('На устройстве нет русских голосов. Установи их в настройках синтеза речи.')),
      );
      return;
    }
    showModalBottomSheet(
      context: context,
      backgroundColor: VektorColors.panel,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text('Голос', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
            ),
            for (var i = 0; i < voices.length; i++)
              ListTile(
                title: Text('Голос ${i + 1}'),
                subtitle: Text(voices[i]['name']!, style: const TextStyle(fontSize: 11)),
                trailing: ctrl.voice.voiceName == voices[i]['name']
                    ? const Icon(Icons.check, color: VektorColors.accent)
                    : null,
                onTap: () async {
                  await ctrl.voice.setVoice(voices[i]['name']!);
                  await ctrl.voice.speak('Привет! Так звучит этот голос.');
                  if (ctx.mounted) Navigator.pop(ctx);
                },
              ),
          ],
        ),
      ),
    );
  }

  String get _label {
    switch (_state) {
      case _VState.listening:
        return 'Слушаю…';
      case _VState.thinking:
        return 'Думаю…';
      case _VState.speaking:
        return 'Отвечаю…';
      case _VState.idle:
        return 'Нажми на круг, чтобы говорить';
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Голосовой режим'),
        actions: [
          IconButton(tooltip: 'Голос', icon: const Icon(Icons.record_voice_over_outlined), onPressed: _pickVoice),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            const Spacer(),
            GestureDetector(
              onTap: () {
                final v = context.read<VektorController>().voice;
                if (_state == _VState.speaking) {
                  v.stopSpeaking();
                } else if (_state == _VState.listening) {
                  v.stopListening().then((_) => _process());
                } else if (_state == _VState.idle) {
                  _listen();
                }
              },
              child: AnimatedBuilder(
                animation: _pulse,
                builder: (_, __) {
                  final active = _state == _VState.listening || _state == _VState.speaking;
                  final k = active ? 1 + _pulse.value * 0.14 : 1.0;
                  return Container(
                    width: 170 * k,
                    height: 170 * k,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: RadialGradient(colors: [
                        VektorColors.accent.withValues(alpha: _state == _VState.thinking ? 0.5 : 0.95),
                        VektorColors.accent.withValues(alpha: 0.25),
                      ]),
                      boxShadow: [
                        BoxShadow(
                          color: VektorColors.accent.withValues(alpha: 0.35),
                          blurRadius: 40 * k,
                          spreadRadius: 4,
                        ),
                      ],
                    ),
                    child: Icon(
                      _state == _VState.speaking ? Icons.volume_up_rounded : Icons.mic_rounded,
                      size: 56,
                      color: Colors.white,
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: 28),
            Text(_label, style: const TextStyle(fontSize: 16, color: VektorColors.muted)),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text(_error!, style: const TextStyle(color: VektorColors.error), textAlign: TextAlign.center),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
              child: Text(
                _state == _VState.speaking || _state == _VState.thinking && _answer.isNotEmpty ? _answer : _heard,
                maxLines: 6,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 17, height: 1.4, fontFamily: 'serif'),
              ),
            ),
            const Spacer(),
            Padding(
              padding: const EdgeInsets.only(bottom: 24),
              child: TextButton.icon(
                onPressed: () => Navigator.pop(context),
                icon: const Icon(Icons.close),
                label: const Text('Завершить'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
