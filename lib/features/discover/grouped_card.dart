import 'package:flutter/material.dart';

/// A row of [GroupedCard]: what leads it, its text and a chevron.
class GroupedRow {
  const GroupedRow({this.key, required this.title, required this.onTap, this.leading});
  final Key? key;
  final String title;
  final VoidCallback onTap;
  final Widget? leading;
}

/// Rows in one card, like "Information" on the sheet of a coffee: the card of
/// the theme, rows with a thin line between them.
class GroupedCard extends StatelessWidget {
  const GroupedCard({super.key, required this.rows, this.rowHeight = 52});
  final List<GroupedRow> rows;
  final double rowHeight;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          for (final (i, row) in rows.indexed) ...[
            if (i > 0) Divider(height: 1, thickness: 1, color: scheme.outlineVariant),
            InkWell(
              key: row.key,
              onTap: row.onTap,
              child: SizedBox(
                height: rowHeight,
                child: Padding(
                  padding: const EdgeInsets.only(left: 16, right: 12),
                  child: Row(
                    children: [
                      if (row.leading != null) ...[row.leading!, const SizedBox(width: 14)],
                      Expanded(
                        child: Text(
                          row.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodyLarge,
                        ),
                      ),
                      Icon(Icons.chevron_right, color: scheme.onSurfaceVariant),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
