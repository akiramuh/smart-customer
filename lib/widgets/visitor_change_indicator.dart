import 'package:flutter/material.dart';

/// Menampilkan perubahan jumlah pengunjung dibandingkan snapshot sebelumnya.
class VisitorChangeIndicator extends StatelessWidget {
  const VisitorChangeIndicator({
    super.key,
    required this.currentValue,
    required this.previousValue,
  });

  final double currentValue;
  final double? previousValue;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final previous = previousValue;

    if (previous == null) {
      return _buildIndicator(
        colors: colors,
        symbol: '•',
        label: 'Belum ada data pembanding',
        description: 'Diperlukan minimal dua snapshot untuk melihat perubahan.',
        color: colors.onSurfaceVariant,
      );
    }

    final difference = currentValue.round() - previous.round();

    if (difference > 0) {
      return _buildIndicator(
        colors: colors,
        symbol: '▲',
        label: 'Naik $difference orang',
        description: 'Dibandingkan snapshot sebelumnya',
        color: colors.primary,
      );
    }

    if (difference < 0) {
      return _buildIndicator(
        colors: colors,
        symbol: '▼',
        label: 'Turun ${difference.abs()} orang',
        description: 'Dibandingkan snapshot sebelumnya',
        color: colors.error,
      );
    }

    return _buildIndicator(
      colors: colors,
      symbol: '—',
      label: 'Tidak berubah',
      description: 'Dibandingkan snapshot sebelumnya',
      color: colors.onSurfaceVariant,
    );
  }

  Widget _buildIndicator({
    required ColorScheme colors,
    required String symbol,
    required String label,
    required String description,
    required Color color,
  }) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.09),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Text(
            symbol,
            style: TextStyle(
              color: color,
              fontSize: 17,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    color: color,
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  description,
                  style: TextStyle(
                    color: colors.onSurfaceVariant,
                    fontSize: 10,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
