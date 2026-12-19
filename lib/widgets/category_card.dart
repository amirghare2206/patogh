import 'package:flutter/material.dart';
import 'package:patogh/models/patogh_category.dart';
import 'package:patogh/theme/patogh_theme.dart';

class CategoryCard extends StatelessWidget {
  final PatoghCategory category;
  final VoidCallback onTap;

  const CategoryCard({super.key, required this.category, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: PatoghTheme.surface,
      borderRadius: BorderRadius.circular(22),
      shadowColor: Colors.black.withAlpha(20),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(22),
        child: Container(
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(22), border: Border.all(color: PatoghTheme.border.withAlpha(170))),
          padding: const EdgeInsets.fromLTRB(8, 11, 8, 9),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 52,
                height: 52,
                padding: const EdgeInsets.all(7),
                decoration: BoxDecoration(
                  color: category.accent.withAlpha(34),
                  borderRadius: BorderRadius.circular(17),
                ),
                child: category.logoUrl != null
                    ? ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: Image.network(
                          category.logoUrl!,
                          fit: BoxFit.cover,
                          errorBuilder: (_, _, _) => Icon(
                            category.icon,
                            color: category.accent,
                            size: 31,
                          ),
                        ),
                      )
                    : Icon(category.icon, color: category.accent, size: 31),
              ),
              const SizedBox(height: 8),
              Text(
                category.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: PatoghTheme.text,
                  fontWeight: FontWeight.w900,
                  fontSize: 12,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                category.subtitle,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: PatoghTheme.muted,
                  fontSize: 10,
                  height: 1.25,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
