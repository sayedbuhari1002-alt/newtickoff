import 'package:flutter/material.dart';

import '../../core/utils/date_utils.dart';
import '../../state/app_state.dart';

String _points(double value) => value.toStringAsFixed(6)
    .replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '');

ReviewChanges reviewHistory(BuildContext context) => (changes) async {
  if (!context.mounted) return false;
  return await showDialog<bool>(
    context: context,
    builder: (dialog) => AlertDialog(
      title: const Text('Review past day'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final change in changes) ...[
              Text(dateKey(change.before.date),
                  style: Theme.of(dialog).textTheme.titleMedium),
              const SizedBox(height: 8),
              Text('Score   ${_points(change.before.netScore)} → ${_points(change.after.netScore)}'),
              if (change.before.deficit > 0 || change.after.deficit > 0)
                Text('Deficit   ${_points(change.before.deficit)} → ${_points(change.after.deficit)}'),
              Text('Target   ${_points(change.before.target)} → ${_points(change.after.target)}'),
              Text('Remaining   ${_points(change.before.remaining)} → ${_points(change.after.remaining)}'),
              const SizedBox(height: 12),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(dialog, false),
            child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(dialog, true),
            child: const Text('Apply change')),
      ],
    ),
  ) ?? false;
};
