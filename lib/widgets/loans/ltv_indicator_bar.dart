import 'package:flutter/material.dart';

import '../common/app_colors.dart';

/// Thanh chỉ số LTV (Loan-to-Value) - Tỷ lệ dư nợ trên giá trị tài sản bảo đảm
/// Đổi màu linh hoạt theo mức độ an toàn chuẩn Backend:
/// <= 70%: Xanh lá (An toàn)
/// 70% - 85%: Vàng cam (Cảnh báo)
/// > 85%: Đỏ (Nguy cơ cao)
class LtvIndicatorBar extends StatelessWidget {
  final double ltvRatio; // ví dụ: 0.45 (45%)
  final double? outstandingAmount;
  final double? collateralValue;
  final bool showDetailText;
  final double? sharedSecuredDebt;
  final int sharedLoanCount;
  final String debtLabel;
  final String collateralLabel;

  const LtvIndicatorBar({
    super.key,
    required this.ltvRatio,
    this.outstandingAmount,
    this.collateralValue,
    this.showDetailText = true,
    this.sharedSecuredDebt,
    this.sharedLoanCount = 0,
    this.debtLabel = 'Dư nợ',
    this.collateralLabel = 'TSBĐ',
  });

  String _formatCurrency(num amount) {
    final str = amount.round().toString();
    final buffer = StringBuffer();
    for (int i = 0; i < str.length; i++) {
      if (i > 0 && (str.length - i) % 3 == 0) {
        buffer.write('.');
      }
      buffer.write(str[i]);
    }
    return '${buffer.toString()} đ';
  }

  double get _effectiveRatio {
    if (sharedLoanCount > 1 &&
        sharedSecuredDebt != null &&
        collateralValue != null &&
        collateralValue! > 0) {
      return sharedSecuredDebt! / collateralValue!;
    }
    return ltvRatio;
  }

  Color get statusColor {
    final ratio = _effectiveRatio;
    if (ratio <= 0.70) return AppColors.success;
    if (ratio <= 0.85) return AppColors.warning;
    return AppColors.error;
  }

  String get statusLabel {
    final ratio = _effectiveRatio;
    if (ratio <= 0.70) return 'An toàn (≤70%)';
    if (ratio <= 0.85) return 'Cảnh báo (70-85%)';
    return 'Nguy cơ cao (>85%)';
  }

  String _formatPercent(double ratio) {
    final pct = ratio * 100;
    if ((pct - pct.round()).abs() < 0.05) {
      return '${pct.round()}%';
    }
    return '${pct.toStringAsFixed(1)}%';
  }

  @override
  Widget build(BuildContext context) {
    final effective = _effectiveRatio;
    final percentText = _formatPercent(effective);
    final color = statusColor;

    return Container(
      padding: const EdgeInsets.all(14.0),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14.0),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(
                child: Row(
                  children: [
                    Icon(
                      Icons.shield_outlined,
                      size: 18.0,
                      color: AppColors.primary,
                    ),
                    SizedBox(width: 6.0),
                    Expanded(
                      child: Text(
                        'Tỷ lệ bảo đảm nợ (LTV)',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13.0,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textPrimary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8.0),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 130.0),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8.0,
                    vertical: 3.0,
                  ),
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(8.0),
                  ),
                  child: Text(
                    statusLabel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11.0,
                      fontWeight: FontWeight.w700,
                      color: color,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10.0),
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Dư nợ / Giá trị TSBĐ',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.0,
                    color: AppColors.textSecondary,
                  ),
                ),
              ),
              const SizedBox(width: 8.0),
              Text(
                percentText,
                style: TextStyle(
                  fontSize: 16.0,
                  fontWeight: FontWeight.w800,
                  color: color,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8.0),
          ClipRRect(
            borderRadius: BorderRadius.circular(6.0),
            child: LinearProgressIndicator(
              value: effective.clamp(0.0, 1.0),
              minHeight: 8.0,
              backgroundColor: AppColors.border,
              valueColor: AlwaysStoppedAnimation<Color>(color),
            ),
          ),
          if (showDetailText &&
              outstandingAmount != null &&
              collateralValue != null) ...[
            const SizedBox(height: 10.0),
            Row(
              children: [
                Expanded(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      '$debtLabel: ${_formatCurrency(outstandingAmount!)}',
                      style: const TextStyle(
                        fontSize: 11.0,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8.0),
                Expanded(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerRight,
                    child: Text(
                      '$collateralLabel: ${_formatCurrency(collateralValue!)}',
                      style: const TextStyle(
                        fontSize: 11.0,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
          if (sharedLoanCount > 1 &&
              sharedSecuredDebt != null &&
              collateralValue != null &&
              collateralValue! > 0) ...[
            const SizedBox(height: 8.0),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(
                horizontal: 10.0,
                vertical: 6.0,
              ),
              decoration: BoxDecoration(
                color: AppColors.warning.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(8.0),
                border: Border.all(
                  color: AppColors.warning.withValues(alpha: 0.25),
                ),
              ),
              child: Text(
                'TSBĐ dùng chung cho $sharedLoanCount khoản vay • Khoản này: ${_formatCurrency(outstandingAmount ?? 0)} (${(ltvRatio * 100).round()}%) • Tổng nợ trên TSBĐ: ${_formatCurrency(sharedSecuredDebt!)}',
                style: const TextStyle(
                  fontSize: 11.0,
                  color: AppColors.warning,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
