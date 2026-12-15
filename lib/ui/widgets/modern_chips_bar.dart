import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../models/feed_chip_model.dart';

class ModernChipsBar extends StatelessWidget {
  const ModernChipsBar({
    super.key,
    required this.chips,
    required this.selectedId,
    required this.onSelected,
  });

  final List<FeedChipModel> chips;
  final String selectedId;
  final ValueChanged<FeedChipModel> onSelected;

  static const unselected = Color(0xFF272727);

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 48,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        itemCount: chips.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (context, index) {
          final chip = chips[index];
          final selected = chip.id == selectedId;
          return Material(
            color: selected ? Colors.white : unselected,
            shape: const StadiumBorder(),
            child: InkWell(
              onTap: () {
                unawaited(HapticFeedback.selectionClick());
                onSelected(chip);
              },
              customBorder: const StadiumBorder(),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: Center(
                  child: Text(
                    chip.label,
                    style: TextStyle(
                      color: selected ? Colors.black : Colors.white,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                      fontSize: 13,
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
