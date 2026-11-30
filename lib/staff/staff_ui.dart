// Shared look for the staff phone app: one input style, one card style and
// one page header, so every staff screen looks the same.
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../theme/tek_tokens.dart';

final _rupee0 =
    NumberFormat.currency(locale: 'en_IN', symbol: '₹', decimalDigits: 0);
final _rupee2 =
    NumberFormat.currency(locale: 'en_IN', symbol: '₹', decimalDigits: 2);

/// ₹1,250 or ₹1,250.50
String staffRs(num v) =>
    v == v.roundToDouble() ? _rupee0.format(v) : _rupee2.format(v);

InputDecoration staffInput(String label,
        {IconData? icon, String? hint, String? error, String? prefix}) =>
    InputDecoration(
      labelText: label,
      hintText: hint,
      errorText: error,
      errorMaxLines: 2,
      prefixText: prefix,
      labelStyle: const TextStyle(color: TekColors.textSecondary),
      hintStyle: const TextStyle(color: TekColors.textMuted),
      prefixIcon:
          icon == null ? null : Icon(icon, color: TekColors.textSecondary),
      filled: true,
      fillColor: TekColors.bgCard,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: TekColors.border),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: TekColors.border),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: TekColors.primaryLight, width: 1.5),
      ),
    );

const staffText = TextStyle(color: TekColors.textPrimary);

/// Page title + optional subtitle and trailing widget.
class StaffPageHeader extends StatelessWidget {
  final String title;
  final String? subtitle;
  final Widget? trailing;
  const StaffPageHeader(this.title, {super.key, this.subtitle, this.trailing});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 12, 6),
        child: Row(children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        color: TekColors.textPrimary,
                        fontSize: 20,
                        fontWeight: FontWeight.w800)),
                if (subtitle != null)
                  Text(subtitle!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          color: TekColors.textMuted, fontSize: 12.5)),
              ],
            ),
          ),
          if (trailing != null) trailing!,
        ]),
      );
}

/// Plain rounded card.
class StaffCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  final Color? color;
  const StaffCard(
      {super.key,
      required this.child,
      this.padding = const EdgeInsets.all(14),
      this.onTap,
      this.color});

  @override
  Widget build(BuildContext context) => Material(
        color: color ?? TekColors.bgCard,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: TekColors.border),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(padding: padding, child: child),
        ),
      );
}

/// Cash / UPI choice.
class StaffModeChips extends StatelessWidget {
  final String value;
  final ValueChanged<String> onChanged;
  const StaffModeChips(
      {super.key, required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) => Wrap(spacing: 8, children: [
        for (final m in const ['Cash', 'UPI'])
          ChoiceChip(
            key: ValueKey('mode-$m'),
            label: Text(m == 'Cash' ? 'Cash (പണം)' : 'UPI / GPay'),
            selected: value == m,
            onSelected: (_) => onChanged(m),
          ),
      ]);
}
