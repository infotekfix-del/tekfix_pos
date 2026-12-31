import 'package:flutter/material.dart';
import '../../theme/tek_tokens.dart';
import 'dashboard_tokens.dart';

class TekStat {
  final String label;
  final String value;
  final String note;
  final VoidCallback? onTap;

  const TekStat(this.label, this.value, this.note, {this.onTap});
}

/// The day's figures in one ruled strip: four across, or two by two on a phone.
class TekStatStrip extends StatelessWidget {
  final List<TekStat> stats;

  const TekStatStrip(this.stats, {super.key});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, box) {
      final perRow = box.maxWidth >= 720 ? stats.length : 2;
      return DecoratedBox(
        decoration: DashboardColors.panel(),
        child: Column(children: [
          for (var i = 0; i < stats.length; i += perRow) ...[
            if (i > 0) const Divider(height: 1),
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var j = i; j < i + perRow && j < stats.length; j++) ...[
                    if (j > i) const VerticalDivider(width: 1),
                    Expanded(child: _cell(stats[j])),
                  ],
                ],
              ),
            ),
          ],
        ]),
      );
    });
  }

  Widget _cell(TekStat s) => Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: s.onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(s.label,
                    style: DashboardTypography.malayalam(fontSize: 13)),
                const SizedBox(height: 4),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    s.value,
                    style: DashboardTypography.poppins(
                        fontSize: 20, fontWeight: FontWeight.w600),
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  s.note,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: DashboardTypography.malayalam(fontSize: 12),
                ),
              ],
            ),
          ),
        ),
      );
}

/// One figure in its own box, for grids and scrolling rows.
class TekStatBox extends StatelessWidget {
  final String label;
  final String value;
  final String? note;
  final double? width;
  final bool selected;
  final VoidCallback? onTap;

  const TekStatBox(this.label, this.value,
      {super.key, this.note, this.width, this.selected = false, this.onTap});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      child: Material(
        color: selected ? TekColors.primarySoft : TekColors.bgCard,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(4),
          side: BorderSide(
              color: selected ? TekColors.primary : TekColors.border),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(4),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: DashboardTypography.malayalam(fontSize: 12)),
                const SizedBox(height: 2),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(value,
                      style: DashboardTypography.poppins(
                          fontSize: 17, fontWeight: FontWeight.w600)),
                ),
                if (note != null)
                  Text(note!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: DashboardTypography.malayalam(fontSize: 11)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
