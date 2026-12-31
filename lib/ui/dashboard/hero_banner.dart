import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'dashboard_tokens.dart';

/// Top of the dashboard: the date, one line about today, and New Sale.
class TekHeroBanner extends StatelessWidget {
  /// Shown next to the date, e.g. shop hours.
  final String? customDateNote;
  final String summary;
  final VoidCallback? onPrimaryAction;

  const TekHeroBanner({
    super.key,
    this.customDateNote,
    this.summary = '',
    this.onPrimaryAction,
  });

  @override
  Widget build(BuildContext context) {
    final note = (customDateNote ?? '').trim();
    final date = DateFormat('EEEE, d MMMM yyyy').format(DateTime.now());
    final text = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          note.isEmpty ? date : '$date, $note',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: DashboardTypography.inter(
              fontSize: 18, fontWeight: FontWeight.w600),
        ),
        if (summary.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(
            summary,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: DashboardTypography.malayalam(fontSize: 13.5),
          ),
        ],
      ],
    );
    if (onPrimaryAction == null) return text;

    final button = FilledButton.icon(
      onPressed: onPrimaryAction,
      icon: const Icon(Icons.add, size: 20),
      label: const Text('പുതിയ ബിൽ'),
    );
    return LayoutBuilder(
      builder: (context, box) => box.maxWidth < 560
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [text, const SizedBox(height: 14), button],
            )
          : Row(children: [
              Expanded(child: text),
              const SizedBox(width: 16),
              button,
            ]),
    );
  }
}
