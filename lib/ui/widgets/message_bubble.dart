// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:share_plus/share_plus.dart';
import '../../core/memory.dart';
import '../theme/vektor_theme.dart';

class MessageBubble extends StatelessWidget {
  final ChatMessage message;
  final VoidCallback? onCopy;
  final VoidCallback? onLike;
  final VoidCallback? onDislike;
  final VoidCallback? onRetry;

  const MessageBubble({
    super.key,
    required this.message,
    this.onCopy,
    this.onLike,
    this.onDislike,
    this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    final isUser = message.role == 'user';

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Column(
        crossAxisAlignment: isUser ? CrossAxisAlignment.end : CrossAxisAlignment.start,
        children: [
          if (isUser)
            Container(
              constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.78),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: const BoxDecoration(
                color: VektorColors.userBubble,
                borderRadius: BorderRadius.only(
                  topLeft: Radius.circular(18),
                  topRight: Radius.circular(18),
                  bottomLeft: Radius.circular(18),
                  bottomRight: Radius.circular(6),
                ),
              ),
              child: message.content.startsWith('![')
                  ? MarkdownBody(data: message.content, selectable: true, imageBuilder: (uri, title, alt) => Padding(padding: const EdgeInsets.only(top: 6), child: ClipRRect(borderRadius: BorderRadius.circular(12), child: _imageWidget(uri))))
                  : Text(message.content, style: const TextStyle(color: VektorColors.text, height: 1.45, fontSize: 15.5)),
            )
          else ...[
            MarkdownBody(
              data: message.content,
              styleSheet: MarkdownStyleSheet(
                p: const TextStyle(
                  color: VektorColors.text,
                  fontSize: 16,
                  height: 1.6,
                  fontFamily: 'serif',
                ),
                code: const TextStyle(
                  backgroundColor: VektorColors.panel,
                  color: VektorColors.text,
                  fontSize: 13.5,
                  fontFamily: 'monospace',
                ),
                codeblockDecoration: BoxDecoration(
                  color: VektorColors.panel,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: VektorColors.border),
                ),
                strong: const TextStyle(fontWeight: FontWeight.w700, color: VektorColors.text),
                a: const TextStyle(color: VektorColors.accent),
                listBullet: const TextStyle(color: VektorColors.text),
              ),
              selectable: true,
              imageBuilder: (uri, title, alt) => Padding(padding: const EdgeInsets.only(top: 8), child: ClipRRect(borderRadius: BorderRadius.circular(12), child: _imageWidget(uri))),
            ),
            const SizedBox(height: 8),
            // Action chips like original: Копировать | Поделиться | Озвучить | Ещё раз
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                _chip(context, Icons.copy_rounded, 'Копировать', onCopy),
                _chip(context, Icons.ios_share_rounded, 'Поделиться', () {
                  Share.share(message.content);
                }),
                _chip(context, Icons.volume_up_outlined, 'Озвучить', () async {
                  final tts = FlutterTts();
                  await tts.setLanguage('ru-RU');
                  await tts.setSpeechRate(0.48);
                  await tts.speak(message.content);
                }),
                _chip(context, Icons.refresh_rounded, 'Ещё раз', onRetry),
                _chip(context, Icons.thumb_up_alt_outlined, 'Полезно', onLike),
                _chip(context, Icons.thumb_down_alt_outlined, 'Плохо', onDislike),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _imageWidget(Uri uri) {
    if (uri.data != null) return Image.memory(uri.data!.contentAsBytes(), fit: BoxFit.contain);
    return Image.network(uri.toString(), fit: BoxFit.contain);
  }

  Widget _chip(BuildContext context, IconData icon, String label, VoidCallback? onTap) {
    return Material(
      color: VektorColors.card,
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 15, color: VektorColors.muted),
              const SizedBox(width: 6),
              Text(label, style: const TextStyle(fontSize: 12.5, color: VektorColors.muted)),
            ],
          ),
        ),
      ),
    );
  }
}
