// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/memory.dart';
import '../../core/modes.dart';
import '../../main.dart';
import '../../services/vektor_service.dart';
import '../theme/vektor_theme.dart';

const Map<EngineMode, String> _engineLabels = {
  EngineMode.cloud: 'Cloudflare (основной)',
  EngineMode.hybrid: 'Гибрид (облако → локальная)',
  EngineMode.local: 'Только локальная (бета)',
};

class SideDrawer extends StatelessWidget {
  final void Function(String mode) onNewChat;
  final void Function(ChatSession) onSelectSession;
  final void Function(String id) onDeleteSession;
  final VoidCallback onExportZip;

  const SideDrawer({
    super.key,
    required this.onNewChat,
    required this.onSelectSession,
    required this.onDeleteSession,
    required this.onExportZip,
  });

  @override
  Widget build(BuildContext context) {
    final ctrl = context.watch<VektorController>();
    return Drawer(
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Vektor',
                    style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700, fontFamily: 'serif'),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Cloudflare · локальная бета: ${ctrl.model.size}',
                    style: const TextStyle(fontSize: 12, color: VektorColors.muted),
                  ),
                ],
              ),
            ),
            const Divider(color: VektorColors.border),
            ListTile(
              leading: const Icon(Icons.add, color: VektorColors.accent),
              title: const Text('Новый чат'),
              onTap: () {
                Navigator.pop(context);
                onNewChat(ctrl.modeId);
              },
            ),
            ListTile(
              leading: const Icon(Icons.code, color: VektorColors.muted),
              title: const Text('VKTR Code'),
              onTap: () {
                Navigator.pop(context);
                onNewChat('code');
              },
            ),
            ListTile(
              leading: const Icon(Icons.school_outlined, color: VektorColors.muted),
              title: const Text('Учёба'),
              onTap: () {
                Navigator.pop(context);
                onNewChat('study');
              },
            ),
            ListTile(
              leading: const Icon(Icons.folder_zip_outlined, color: VektorColors.muted),
              title: const Text('Экспорт ZIP в чат'),
              onTap: () {
                Navigator.pop(context);
                onExportZip();
              },
            ),
            const Divider(color: VektorColors.border),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
              child: Text('Движок', style: TextStyle(color: VektorColors.muted, fontSize: 12)),
            ),
            RadioGroup<EngineMode>(
              groupValue: ctrl.engineMode,
              onChanged: (v) {
                if (v != null) ctrl.setEngineMode(v);
              },
              child: Column(
                children: [
                  for (final m in EngineMode.values)
                    RadioListTile<EngineMode>(
                      dense: true,
                      value: m,
                      activeColor: VektorColors.accent,
                      title: Text(
                        _engineLabels[m]!,
                        style: const TextStyle(fontSize: 13.5),
                      ),
                    ),
                ],
              ),
            ),
            const Divider(color: VektorColors.border),
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 8, 16, 4),
              child: Text('Чаты', style: TextStyle(color: VektorColors.muted, fontSize: 12)),
            ),
            Expanded(
              child: FutureBuilder<List<ChatSession>>(
                future: ctrl.listSessions(),
                builder: (ctx, snap) {
                  final list = snap.data ?? [];
                  if (list.isEmpty) {
                    return const Center(
                      child: Text('Нет чатов', style: TextStyle(color: VektorColors.muted)),
                    );
                  }
                  return ListView.builder(
                    itemCount: list.length,
                    itemBuilder: (_, i) {
                      final s = list[i];
                      final active = ctrl.currentSession?.id == s.id;
                      return ListTile(
                        selected: active,
                        selectedTileColor: VektorColors.card,
                        title: Text(
                          s.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontWeight: active ? FontWeight.w600 : FontWeight.normal),
                        ),
                        subtitle: Text(
                          kModes[s.mode]?.title ?? s.mode,
                          style: const TextStyle(fontSize: 11, color: VektorColors.muted),
                        ),
                        onTap: () {
                          Navigator.pop(context);
                          onSelectSession(s);
                        },
                        trailing: IconButton(
                          icon: const Icon(Icons.delete_outline, size: 18),
                          color: VektorColors.muted,
                          onPressed: () => onDeleteSession(s.id),
                        ),
                      );
                    },
                  );
                },
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(12),
              child: Text(
                'Основной ИИ: Cloudflare Worker\nЛокальная модель — бета, учится на ответах',
                style: TextStyle(fontSize: 11, color: VektorColors.muted.withValues(alpha: 0.8), height: 1.4),
                textAlign: TextAlign.center,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
