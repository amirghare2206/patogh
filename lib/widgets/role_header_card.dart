import 'package:flutter/material.dart';
import 'package:patogh/models/user_role.dart';
import 'package:patogh/theme/patogh_theme.dart';

class RoleHeaderCard extends StatelessWidget {
  final UserRole role;
  final String title;
  final String subtitle;
  final IconData icon;
  final Widget? trailing;

  const RoleHeaderCard({super.key, required this.role, required this.title,
    required this.subtitle, required this.icon, this.trailing});

  @override
  Widget build(BuildContext context) {
    final accent = PatoghTheme.accentForRole(role);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        gradient: LinearGradient(begin: Alignment.topRight, end: Alignment.bottomLeft,
          colors: [accent.withAlpha(34), PatoghTheme.surface]),
        border: Border.all(color: accent.withAlpha(95)),
      ),
      child: Row(children: [
        Container(width: 48, height: 48, decoration: BoxDecoration(
          color: accent.withAlpha(38), borderRadius: BorderRadius.circular(16)),
          child: Icon(icon, color: accent, size: 25)),
        const SizedBox(width: 12),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
          const SizedBox(height: 4),
          Text(subtitle, style: const TextStyle(color: PatoghTheme.muted, fontSize: 11, height: 1.55)),
          const SizedBox(height: 7),
          Container(padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
            decoration: BoxDecoration(color: accent.withAlpha(28), borderRadius: BorderRadius.circular(20)),
            child: Text(role.label, style: TextStyle(color: accent, fontSize: 10, fontWeight: FontWeight.w700))),
        ])),
        if (trailing != null) ...[const SizedBox(width: 8), trailing!],
      ]),
    );
  }
}
