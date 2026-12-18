// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:speech_to_text/speech_to_text.dart' as stt;
import 'package:cross_file/cross_file.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../core/memory.dart';
import '../../core/modes.dart';
import '../../services/cloud_client.dart' show CancelledException;
import '../../main.dart';
import '../theme/vektor_theme.dart';
import '../widgets/message_bubble.dart';
import '../widgets/side_drawer.dart';
import '../widgets/thinking_panel.dart';

class ChatScreen extends StatefulWidget {
  const ChatScreen({super.key});

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final _ctrl = TextEditingController();
  final _scroll = ScrollController();
  bool _busy = false;
  bool _showZipBanner = false;
  XFile? _lastZip;
  final ImagePicker _picker = ImagePicker();
  final stt.SpeechToText _speech = stt.SpeechToText();
  bool _listening = false;

  @override
  void dispose() {
    _ctrl.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final text = _ctrl.text.trim();
    if (text.isEmpty || _busy) return;
    _ctrl.clear();
    setState(() => _busy = true);
    final ctrl = context.read<VektorController>();
    try {
      await ctrl.send(text);
      _scrollToEnd();
    } on CancelledException {
      // пользователь сам отменил запрос — ошибку не показываем
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Ошибка: $e'), backgroundColor: VektorColors.error),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _scrollToEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.animateTo(
          _scroll.position.maxScrollExtent + 120,
          duration: const Duration(milliseconds: 280),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> _showPlusMenu() async {
    showModalBottomSheet(
      context: context,
      backgroundColor: VektorColors.panel,
      builder: (sheetContext) => SafeArea(child: Column(mainAxisSize: MainAxisSize.min, children: [
        ListTile(leading: const Icon(Icons.image_outlined), title: const Text('Создать изображение'), onTap: () { Navigator.pop(sheetContext); _askImagePrompt(); }),
        ListTile(leading: const Icon(Icons.photo_library_outlined), title: const Text('Обработать фото'), onTap: () { Navigator.pop(sheetContext); _pickAndAnalyzeImage(); }),
        ListTile(leading: const Icon(Icons.travel_explore), title: const Text('Поиск в интернете'), onTap: () { Navigator.pop(sheetContext); _askSearchQuery(); }),
      ])),
    );
  }

  Future<void> _askImagePrompt() async {
    final prompt = await _askText('Создание изображения', 'Что нужно нарисовать?');
    if (prompt == null || prompt.trim().isEmpty || !mounted) return;
    await _runFeature(() => context.read<VektorController>().generateImage(prompt.trim()));
  }

  Future<void> _askSearchQuery() async {
    final query = await _askText('Поиск в интернете', 'Что найти?');
    if (query == null || query.trim().isEmpty || !mounted) return;
    await _runFeature(() => context.read<VektorController>().searchWeb(query.trim()));
  }

  Future<String?> _askText(String title, String hint) async {
    final field = TextEditingController();
    return showDialog<String>(context: context, builder: (ctx) => AlertDialog(
      backgroundColor: VektorColors.panel,
      title: Text(title),
      content: TextField(controller: field, autofocus: true, maxLines: 3, decoration: InputDecoration(hintText: hint)),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Отмена')), TextButton(onPressed: () => Navigator.pop(ctx, field.text), child: const Text('Продолжить'))],
    ));
  }

  Future<void> _pickAndAnalyzeImage() async {
    try {
      final file = await _picker.pickImage(source: ImageSource.gallery, imageQuality: 82, maxWidth: 1800);
      if (file == null) return;
      final bytes = await file.readAsBytes();
      final ext = file.name.toLowerCase();
      final mime = ext.endsWith('.png') ? 'image/png' : ext.endsWith('.webp') ? 'image/webp' : 'image/jpeg';
      await _runFeature(() => context.read<VektorController>().analyzeImage(bytes, mimeType: mime));
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Не удалось открыть фото: $e')));
    }
  }

  Future<void> _runFeature(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try { await action(); _scrollToEnd(); }
    catch (e) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Ошибка: $e'), backgroundColor: VektorColors.error)); }
    finally { if (mounted) setState(() => _busy = false); }
  }

  Future<void> _toggleVoice() async {
    if (_listening) {
      await _speech.stop();
      if (mounted) setState(() => _listening = false);
      return;
    }
    final available = await _speech.initialize(onStatus: (status) { if (status == 'done' && mounted) setState(() => _listening = false); }, onError: (_) { if (mounted) setState(() => _listening = false); });
    if (!available) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Распознавание речи недоступно на устройстве'))); return; }
    if (mounted) setState(() => _listening = true);
    await _speech.listen(localeId: 'ru_RU', onResult: (result) { if (mounted) setState(() => _ctrl.text = result.recognizedWords); });
  }

  Future<void> _exportZip() async {
    final ctrl = context.read<VektorController>();
    setState(() => _busy = true);
    try {
      final file = await ctrl.createExportZip();
      if (!mounted) return;
      setState(() {
        _lastZip = file;
        _showZipBanner = true;
      });
      final msg = ChatMessage(
        id: DateTime.now().millisecondsSinceEpoch.toString(),
        role: 'assistant',
        content: '📦 **ZIP готов и выдан в чат**\n\n'
            'Файл: `${file.name}`\n\n'
            'Содержит базу знаний, текущий чат и сводку сессий.\n'
            'Нажми **Поделиться**, чтобы сохранить или отправить.',
        ts: DateTime.now(),
        meta: {'source': 'zip', 'file': file.name},
      );
      await ctrl.addLocalMessage(msg);
      _scrollToEnd();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Ошибка ZIP: $e')));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _shareLastZip() async {
    if (_lastZip == null) return;
    await context.read<VektorController>().shareZip(_lastZip!);
  }

  void _showModePicker() {
    final ctrl = context.read<VektorController>();
    showModalBottomSheet(
      context: context,
      backgroundColor: VektorColors.panel,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (ctx) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Padding(
                padding: EdgeInsets.all(16),
                child: Text('Режим мышления', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
              ),
              ...kModes.entries.map((e) {
                final active = ctrl.modeId == e.key;
                return ListTile(
                  title: Text(e.value.title),
                  trailing: active ? const Icon(Icons.check, color: VektorColors.accent) : null,
                  selected: active,
                  onTap: () {
                    ctrl.setMode(e.key);
                    Navigator.pop(ctx);
                  },
                );
              }),
              const SizedBox(height: 8),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = context.watch<VektorController>();
    final modeTitle = kModes[ctrl.modeId]?.title ?? ctrl.modeId;

    return Scaffold(
      drawer: SideDrawer(
        onNewChat: (mode) async => ctrl.newChat(mode: mode),
        onSelectSession: (s) async => ctrl.switchSession(s),
        onDeleteSession: (id) async => ctrl.deleteSession(id),
        onExportZip: _exportZip,
      ),
      appBar: AppBar(
        title: Row(
          children: [
            const Text('Vektor'),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                border: Border.all(color: VektorColors.accent),
                borderRadius: BorderRadius.circular(6),
              ),
              child: const Text(
                'BETA',
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1.1,
                  color: VektorColors.accent,
                ),
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Новый чат',
            icon: const Icon(Icons.edit_outlined),
            onPressed: () => ctrl.newChat(),
          ),
          IconButton(
            tooltip: 'Экспорт ZIP',
            icon: const Icon(Icons.archive_outlined),
            onPressed: _busy ? null : _exportZip,
          ),
        ],
      ),
      body: Column(
        children: [
          if (_showZipBanner && _lastZip != null)
            Material(
              color: VektorColors.card,
              child: ListTile(
                leading: const Icon(Icons.folder_zip, color: VektorColors.accent),
                title: Text(
                  _lastZip!.name,
                  style: const TextStyle(fontSize: 14),
                ),
                subtitle: const Text('ZIP готов — поделиться', style: TextStyle(fontSize: 12)),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextButton(onPressed: _shareLastZip, child: const Text('Поделиться')),
                    IconButton(
                      icon: const Icon(Icons.close, size: 18),
                      onPressed: () => setState(() => _showZipBanner = false),
                    ),
                  ],
                ),
              ),
            ),
          Expanded(
            child: ListView.builder(
              controller: _scroll,
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
              itemCount: ctrl.messages.length + (ctrl.isThinking ? 1 : 0),
              itemBuilder: (ctx, i) {
                if (ctrl.isThinking && i == ctrl.messages.length) {
                  return ThinkingPanel(steps: ctrl.thinkingSteps);
                }
                final m = ctrl.messages[i];
                return MessageBubble(
                  message: m,
                  onCopy: () {
                    Clipboard.setData(ClipboardData(text: m.content));
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Скопировано'), duration: Duration(seconds: 1)),
                    );
                  },
                  onLike: () => ctrl.feedbackOnLast(positive: true),
                  onDislike: () => ctrl.feedbackOnLast(positive: false),
                  onRetry: () {
                    // simple retry: re-send last user message
                    final users = ctrl.messages.where((x) => x.role == 'user').toList();
                    if (users.isNotEmpty) {
                      final last = users.last;
                      _ctrl.text = last.content;
                      _send();
                    }
                  },
                );
              },
            ),
          ),
          // Bottom input bar — similar to original
          SafeArea(
            child: Container(
              padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
              decoration: const BoxDecoration(
                color: VektorColors.bg,
                border: Border(top: BorderSide(color: VektorColors.border, width: 0.5)),
              ),
              child: Column(
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      // +
                      _roundBtn(Icons.add, _showPlusMenu),
                      const SizedBox(width: 6),
                      // Mode chip
                      GestureDetector(
                        onTap: _showModePicker,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                          decoration: BoxDecoration(
                            color: VektorColors.card,
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(color: VektorColors.border),
                          ),
                          child: Text(
                            'Режим: ${modeTitle.length > 8 ? '${modeTitle.substring(0, 7)}…' : modeTitle}',
                            style: const TextStyle(fontSize: 13, color: VektorColors.text),
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      // Mic placeholder
                      _roundBtn(_listening ? Icons.mic : Icons.mic_none, _toggleVoice),
                      const Spacer(),
                      // Send / Stop
                      Material(
                        color: _busy ? VektorColors.card : VektorColors.text,
                        shape: const CircleBorder(),
                        child: InkWell(
                          customBorder: const CircleBorder(),
                          onTap: _busy
                              ? () {
                                  ctrl.cancel();
                                  setState(() => _busy = false);
                                }
                              : _send,
                          child: SizedBox(
                            width: 44,
                            height: 44,
                            child: Icon(
                              _busy ? Icons.stop_rounded : Icons.arrow_upward_rounded,
                              color: _busy ? VektorColors.text : VektorColors.bg,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _ctrl,
                    minLines: 1,
                    maxLines: 4,
                    textInputAction: TextInputAction.send,
                    onSubmitted: (_) => _send(),
                    decoration: InputDecoration(
                      hintText: 'Спросите о чём угодно',
                      filled: true,
                      fillColor: VektorColors.card,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(22),
                        borderSide: BorderSide.none,
                      ),
                    ),
                    style: const TextStyle(color: VektorColors.text, fontSize: 15),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Vektor',
                    style: TextStyle(fontSize: 10, color: VektorColors.muted.withValues(alpha: 0.7)),
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _roundBtn(IconData icon, VoidCallback onTap) {
    return Material(
      color: VektorColors.card,
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: SizedBox(
          width: 40,
          height: 40,
          child: Icon(icon, size: 20, color: VektorColors.muted),
        ),
      ),
    );
  }
}
