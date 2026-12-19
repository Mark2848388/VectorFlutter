// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'dart:convert';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../core/memory.dart';
import '../theme/vektor_theme.dart';

class MessageBubble extends StatelessWidget {
  final ChatMessage message;
  final VoidCallback? onCopy;
  final VoidCallback? onLike;
  final VoidCallback? onDislike;
  final VoidCallback? onRetry;
  final VoidCallback? onSpeak;

  const MessageBubble({
    super.key,
    required this.message,
    this.onCopy,
    this.onLike,
    this.onDislike,
    this.onRetry,
    this.onSpeak,
  });

  @override
  Widget build(BuildContext context) {
    final isUser = message.role == 'user';
    final meta = message.meta;
    final images = (meta?['images'] as List?)?.cast<String>() ?? const <String>[];
    final imageB64 = meta?['image_b64'] as String?;
    final sources = (meta?['sources'] as List?) ?? const [];

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Column(
        crossAxisAlignment: isUser ? CrossAxisAlignment.end : CrossAxisAlignment.start,
        children: [
          if (isUser && images.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Wrap(
                spacing: 6,
                runSpacing: 6,
                alignment: WrapAlignment.end,
                children: [
                  for (final b in images)
                    ClipRRect(
                      borderRadius: BorderRadius.circular(14),
                      child: Image.memory(base64Decode(b), width: 160, height: 160, fit: BoxFit.cover),
                    ),
                ],
              ),
            ),
          if (isUser && message.content.isNotEmpty)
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
              child: Text(
                message.content,
                style: const TextStyle(color: VektorColors.text, height: 1.45, fontSize: 15.5),
              ),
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
            ),
            if (imageB64 != null) _GeneratedImage(b64: imageB64),
            if (sources.isNotEmpty) ...[
              const SizedBox(height: 8),
              const Text('Источники', style: TextStyle(fontSize: 12, color: VektorColors.muted)),
              for (var i = 0; i < sources.length; i++)
                InkWell(
                  onTap: () => launchUrl(Uri.parse(sources[i]['url'].toString()), mode: LaunchMode.externalApplication),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    child: Text(
                      '[${i + 1}] ${sources[i]['title']}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 13, color: VektorColors.accent),
                    ),
                  ),
                ),
            ],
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
                _chip(context, Icons.volume_up_outlined, 'Озвучить', onSpeak),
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

class _GeneratedImage extends StatelessWidget {
  final String b64;
  const _GeneratedImage({required this.b64});

  Future<void> _share(BuildContext context) async {
    try {
      await Share.shareXFiles([XFile.fromData(base64Decode(b64), mimeType: 'image/png', name: 'vektor_image.png')]);
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Не удалось поделиться: $e')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: Image.memory(base64Decode(b64), fit: BoxFit.cover),
          ),
          const SizedBox(height: 6),
          TextButton.icon(
            onPressed: () => _share(context),
            icon: const Icon(Icons.save_alt_rounded, size: 18),
            label: const Text('Сохранить / отправить'),
          ),
        ],
      ),
    );
  }
}
