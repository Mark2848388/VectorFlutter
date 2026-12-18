// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import '../../services/vektor_service.dart';
import '../theme/vektor_theme.dart';

class ThinkingPanel extends StatelessWidget {
  final List<ThinkStep> steps;

  const ThinkingPanel({super.key, required this.steps});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: VektorColors.accent.withValues(alpha: 0.9),
                ),
              ),
              const SizedBox(width: 10),
              const Text(
                'Думаю',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  color: VektorColors.text,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          ...List.generate(steps.length, (i) {
            final s = steps[i];
            final isLast = i == steps.length - 1;
            return IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 24,
                    child: Column(
                      children: [
                        Container(
                          width: 10,
                          height: 10,
                          margin: const EdgeInsets.only(top: 4),
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: s.active
                                ? VektorColors.accent
                                : s.done
                                    ? VektorColors.muted
                                    : VektorColors.border,
                          ),
                        ),
                        if (!isLast)
                          Expanded(
                            child: Container(
                              width: 2,
                              color: VektorColors.border,
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Padding(
                      padding: EdgeInsets.only(bottom: isLast ? 0 : 14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            s.title,
                            style: TextStyle(
                              fontSize: 14.5,
                              fontWeight: s.active ? FontWeight.w600 : FontWeight.w500,
                              color: s.active ? VektorColors.text : VektorColors.muted,
                            ),
                          ),
                          if (s.detail != null) ...[
                            const SizedBox(height: 2),
                            Text(
                              s.detail!,
                              style: TextStyle(
                                fontSize: 12.5,
                                color: VektorColors.muted.withValues(alpha: 0.85),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            );
          }),
        ],
      ),
    );
  }
}
