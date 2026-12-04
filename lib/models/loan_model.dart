import 'package:flutter/material.dart';

/// Trạng thái lọc khoản vay
enum LoanStatus {
  all(label: 'Tất cả'),
  active(label: 'Đang hoạt động'),
  closed(label: 'Đã tất toán'),
  overdue(label: 'Quá hạn');

  final String label;
  const LoanStatus({required this.label});
}

/// Mô hình Khoản vay (Loan) chuẩn FinCredit
class LoanModel {
  final int id;
  final int userId;
  final int loanTypeId;
  final String? loanType; // MORTGAGE, CAR, CONSUMER, CREDIT_CARD, OTHER
  final String name;
  final String? lender; // Tên ngân hàng / bên cho vay
  final double principalAmount;
  final double interestRate; // Ví dụ 0.085 tương ứng 8.5%/năm
  final String
  interestMethod; // REDUCING_BALANCE (Dư nợ giảm dần) hoặc FLAT (Gốc ban đầu)
  final int termMonths;
  final DateTime startDate;
  final DateTime? endDate;
  final double outstandingAmount; // Dư nợ còn lại
  final double earlyPaymentFeeRate; // Phí trả nợ trước hạn (ví dụ 0.02 = 2%)
  final String status; // ACTIVE, CLOSED, OVERDUE
  final DateTime? nextPaymentDate;
  final double? nextPaymentAmount;
  final double? ltvRatio;
  final double? sharedSecuredDebt;
  final int sharedLoanCount;
  final double? effectiveLtvRatio;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  const LoanModel({
    required this.id,
    required this.userId,
    required this.loanTypeId,
    this.loanType,
    required this.name,
    this.lender,
    required this.principalAmount,
    required this.interestRate,
    required this.interestMethod,
    required this.termMonths,
    required this.startDate,
    this.endDate,
    required this.outstandingAmount,
    required this.earlyPaymentFeeRate,
    required this.status,
    this.nextPaymentDate,
    this.nextPaymentAmount,
    this.ltvRatio,
    this.sharedSecuredDebt,
    this.sharedLoanCount = 0,
    this.effectiveLtvRatio,
    this.createdAt,
    this.updatedAt,
  });

  /// Khóa định danh loại khoản vay (MORTGAGE, CAR, CONSUMER, CREDIT_CARD, OTHER)
  String get loanTypeKey {
    if (loanType != null && loanType!.trim().isNotEmpty) {
      return loanType!.trim().toUpperCase();
    }
    if (loanTypeId == 2 || isCreditCard) return 'CREDIT_CARD';
    final lower = name.toLowerCase();
    if (lower.contains('nhà') ||
        lower.contains('thế chấp') ||
        lower.contains('bất động sản')) {
      return 'MORTGAGE';
    }
    if (lower.contains('xe') || lower.contains('ô tô')) {
      return 'CAR';
    }
    return 'CONSUMER';
  }

  /// Tên tiếng Việt hiển thị loại khoản vay
  String get loanTypeDisplayName {
    switch (loanTypeKey) {
      case 'MORTGAGE':
        return 'Vay thế chấp / Bất động sản';
      case 'CAR':
        return 'Vay mua xe / Ô tô';
      case 'CONSUMER':
        return 'Vay tiêu dùng / Tín chấp';
      case 'CREDIT_CARD':
        return 'Thẻ tín dụng';
      case 'OTHER':
      default:
        return 'Khoản vay khác';
    }
  }

  /// Lãi suất định dạng phần trăm (%/năm, ví dụ 8.5)
  double get interestRatePercent =>
      interestRate <= 1.0 ? (interestRate * 100.0) : interestRate;

  /// Chuỗi hiển thị lãi suất chuẩn hóa (ví dụ "8.5%/năm")
  String get interestRateFormatted =>
      '${interestRatePercent.toStringAsFixed(1).replaceAll(RegExp(r'\.0$'), '')}%/năm';

  /// Tên hiển thị khoản vay
  String get loanName => name;

  /// Kỳ hạn theo tháng
  int get tenorMonths => termMonths;

  /// Mã hợp đồng chuẩn hóa
  String get loanCode => 'HD-${id.toString().padLeft(4, '0')}';

  /// Tên ngân hàng / bên cho vay
  String get lenderName {
    if (lender != null && lender!.isNotEmpty) {
      return lender!;
    }
    // Trích xuất từ tên khoản vay nếu có
    final lower = name.toLowerCase();
    if (lower.contains('vietcombank') || lower.contains('vcb')) {
      return 'Vietcombank';
    }
    if (lower.contains('techcombank') || lower.contains('tcb')) {
      return 'Techcombank';
    }
    if (lower.contains('mbbank') || lower.contains('mb')) {
      return 'MBBank';
    }
    if (lower.contains('bidv')) {
      return 'BIDV';
    }
    if (lower.contains('vpbank')) {
      return 'VPBank';
    }
    if (lower.contains('vib')) {
      return 'VIB';
    }
    if (lower.contains('fe credit')) {
      return 'FE Credit';
    }
    return 'Ngân hàng / TCTD';
  }

  /// Trạng thái hiển thị tiếng Việt
  String get statusDisplay {
    switch (status.toUpperCase()) {
      case 'ACTIVE':
        return 'Đang vay';
      case 'SETTLED':
        return 'Đã tất toán';
      case 'CLOSED':
        return 'Đã đóng';
      case 'OVERDUE':
        return 'Quá hạn';
      default:
        return status;
    }
  }

  /// Màu sắc theo trạng thái
  Color get statusColor {
    switch (status.toUpperCase()) {
      case 'ACTIVE':
        return const Color(0xFF16A34A);
      case 'SETTLED':
        return const Color(0xFF059669);
      case 'CLOSED':
        return const Color(0xFF64748B);
      case 'OVERDUE':
        return const Color(0xFFDC2626);
      default:
        return const Color(0xFF1976D2);
    }
  }

  /// Ngày bắt đầu định dạng
  String get startDateFormatted =>
      '${startDate.day.toString().padLeft(2, '0')}/${startDate.month.toString().padLeft(2, '0')}/${startDate.year}';

  /// Ngày kết thúc định dạng
  String get endDateFormatted {
    if (endDate != null) {
      return '${endDate!.day.toString().padLeft(2, '0')}/${endDate!.month.toString().padLeft(2, '0')}/${endDate!.year}';
    }
    final calcEnd = DateTime(
      startDate.year,
      startDate.month + termMonths,
      startDate.day,
    );
    return '${calcEnd.day.toString().padLeft(2, '0')}/${calcEnd.month.toString().padLeft(2, '0')}/${calcEnd.year}';
  }

  /// Ngày đến hạn định dạng
  String get nextDueDateFormatted =>
      '${nextDueDate.day.toString().padLeft(2, '0')}/${nextDueDate.month.toString().padLeft(2, '0')}/${nextDueDate.year}';

  /// Kiểm tra có phải thẻ tín dụng không
  bool get isCreditCard =>
      loanTypeId == 2 ||
      name.toLowerCase().contains('thẻ tín dụng') ||
      name.toLowerCase().contains('credit card');

  /// Số tiền gốc đã trả
  double get paidAmount =>
      (principalAmount - outstandingAmount).clamp(0.0, principalAmount);

  /// Tiến độ thanh toán (0.0 -> 1.0)
  double get progressRatio => principalAmount > 0
      ? (paidAmount / principalAmount).clamp(0.0, 1.0)
      : 0.0;

  bool get isActive => status.toUpperCase() == 'ACTIVE';
  bool get isClosed =>
      status.toUpperCase() == 'CLOSED' || status.toUpperCase() == 'SETTLED';
  bool get isSettled => status.toUpperCase() == 'SETTLED';
  bool get isOverdue => status.toUpperCase() == 'OVERDUE';

  /// Điều kiện xóa: Chỉ cho phép xóa khi chưa phát sinh thanh toán hoặc khoản vay đã đóng/tất toán
  bool get canHardDelete => paidAmount <= 0.0 || isClosed;

  /// Ngưỡng quy tắc cho vay tín chấp / không tài sản bảo đảm (đồng bộ với Backend)
  static const double minIncomeForUnsecuredLoan = 3000000.0;
  static const double minUnsecuredLoanAmount = 5000000.0;
  static const double maxUnsecuredLoanCap = 500000000.0;
  static const int unsecuredIncomeMultiplier = 12;
  static const int maxActiveUnsecuredLoans = 3;
  static const double maxUnsecuredDtiRatio = 0.60;

  /// Tính hạn mức vay tín chấp tối đa theo thu nhập hàng tháng
  static double maxUnsecuredLimitForIncome(double monthlyIncome) {
    if (monthlyIncome < minIncomeForUnsecuredLoan) return 0.0;
    return (monthlyIncome * unsecuredIncomeMultiplier).clamp(
      0.0,
      maxUnsecuredLoanCap,
    );
  }

  /// Tính tỷ lệ LTV (%) theo giá trị định giá của tài sản đảm bảo
  double calculateLtv(double collateralValuation) {
    if (collateralValuation <= 0) return 0.0;
    return (principalAmount / collateralValuation) * 100.0;
  }

  /// Ngày thanh toán kỳ tiếp theo
  DateTime get nextDueDate {
    if (nextPaymentDate != null) return nextPaymentDate!;
    final now = DateTime.now();
    DateTime due = DateTime(now.year, now.month, startDate.day);
    if (due.isBefore(now)) {
      due = DateTime(now.year, now.month + 1, startDate.day);
    }
    return due;
  }

  /// Ước tính số tiền thanh toán kỳ tháng tới (khớp công thức lịch phân kỳ Backend: gốc chia đều + lãi theo kỳ)
  double get monthlyInstallmentEstimate {
    if (isClosed || outstandingAmount <= 0) return 0.0;
    if (termMonths <= 0) return 0.0;

    final double monthlyRate = interestRate / 12.0;
    final int remainingMonths = principalAmount > 0
        ? (outstandingAmount / (principalAmount / termMonths)).ceil().clamp(
            1,
            termMonths,
          )
        : termMonths;

    if (interestMethod == 'REDUCING_BALANCE') {
      final double monthlyPrincipal = outstandingAmount / remainingMonths;
      final double monthlyInterest = outstandingAmount * monthlyRate;
      return monthlyPrincipal + monthlyInterest;
    } else {
      // Dư nợ gốc ban đầu: Gốc chia đều + Lãi tính theo gốc ban đầu
      final double monthlyPrincipal = outstandingAmount / remainingMonths;
      final double monthlyInterest = principalAmount * monthlyRate;
      return monthlyPrincipal + monthlyInterest;
    }
  }

  /// Ước tính số tiền thanh toán kỳ tháng tới (alias)
  double get estimatedMonthlyPayment => monthlyInstallmentEstimate;

  LoanModel copyWith({
    int? id,
    int? userId,
    int? loanTypeId,
    String? loanType,
    String? name,
    String? lender,
    double? principalAmount,
    double? interestRate,
    String? interestMethod,
    int? termMonths,
    DateTime? startDate,
    DateTime? endDate,
    double? outstandingAmount,
    double? earlyPaymentFeeRate,
    String? status,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return LoanModel(
      id: id ?? this.id,
      userId: userId ?? this.userId,
      loanTypeId: loanTypeId ?? this.loanTypeId,
      loanType: loanType ?? this.loanType,
      name: name ?? this.name,
      lender: lender ?? this.lender,
      principalAmount: principalAmount ?? this.principalAmount,
      interestRate: interestRate ?? this.interestRate,
      interestMethod: interestMethod ?? this.interestMethod,
      termMonths: termMonths ?? this.termMonths,
      startDate: startDate ?? this.startDate,
      endDate: endDate ?? this.endDate,
      outstandingAmount: outstandingAmount ?? this.outstandingAmount,
      earlyPaymentFeeRate: earlyPaymentFeeRate ?? this.earlyPaymentFeeRate,
      status: status ?? this.status,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  factory LoanModel.fromJson(Map<String, dynamic> json) {
    DateTime? parseDate(dynamic val) {
      if (val == null) {
        return null;
      }
      if (val is DateTime) {
        return val;
      }
      return DateTime.tryParse(val.toString());
    }

    int parseInt(dynamic val, [int fallback = 1]) {
      if (val is num) return val.toInt();
      if (val is String) return int.tryParse(val) ?? fallback;
      return fallback;
    }

    return LoanModel(
      id: parseInt(json['loan_id'] ?? json['id'], 1),
      userId: parseInt(json['user_id'] ?? json['userId'], 1),
      loanTypeId: parseInt(json['loan_type_id'] ?? json['loanTypeId'], 1),
      loanType: json['loan_type']?.toString() ?? json['loanType']?.toString(),
      name: (json['loan_name'] ?? json['name'] ?? 'Khoản vay') as String,
      lender: json['lender_name'] ?? json['lender'] as String?,
      principalAmount:
          (json['principal_amount'] ?? json['principalAmount'] as num?)
              ?.toDouble() ??
          0.0,
      interestRate: (() {
        final raw =
            (json['interest_rate'] ?? json['interestRate'] as num?)
                ?.toDouble() ??
            0.0;
        return raw > 1.0 ? raw / 100.0 : raw;
      })(),
      interestMethod:
          (json['interest_method'] ??
                  json['interestMethod'] ??
                  'REDUCING_BALANCE')
              as String,
      termMonths: parseInt(json['term_months'] ?? json['termMonths'], 12),
      startDate:
          parseDate(json['start_date'] ?? json['startDate']) ?? DateTime.now(),
      endDate: parseDate(json['end_date'] ?? json['endDate']),
      outstandingAmount:
          (json['outstanding_amount'] ?? json['outstandingAmount'] as num?)
              ?.toDouble() ??
          0.0,
      earlyPaymentFeeRate:
          (json['early_payment_fee_rate'] ??
                  json['earlyPaymentFeeRate'] as num?)
              ?.toDouble() ??
          0.02,
      status: (json['status'] ?? 'ACTIVE') as String,
      nextPaymentDate: parseDate(
        json['next_payment_date'] ?? json['nextPaymentDate'],
      ),
      nextPaymentAmount:
          (json['next_payment_amount'] ?? json['nextPaymentAmount'] as num?)
              ?.toDouble(),
      ltvRatio: (() {
        final raw = (json['ltv_ratio'] ?? json['ltvRatio'] as num?)?.toDouble();
        if (raw == null) return null;
        return raw > 1.5 ? raw / 100.0 : raw;
      })(),
      sharedSecuredDebt:
          (json['shared_secured_debt'] ?? json['sharedSecuredDebt'] as num?)
              ?.toDouble(),
      sharedLoanCount: parseInt(
        json['shared_loan_count'] ?? json['sharedLoanCount'],
        0,
      ),
      effectiveLtvRatio: (() {
        final raw =
            (json['effective_ltv_ratio'] ?? json['effectiveLtvRatio'] as num?)
                ?.toDouble();
        if (raw == null) return null;
        return raw > 1.5 ? raw / 100.0 : raw;
      })(),
      createdAt: parseDate(json['created_at'] ?? json['createdAt']),
      updatedAt: parseDate(json['updated_at'] ?? json['updatedAt']),
    );
  }

  Map<String, dynamic> toJson() => {
    'loan_id': id,
    'user_id': userId,
    'loan_type_id': loanTypeId,
    'loan_type': loanTypeKey,
    'loan_name': name,
    'lender_name': lender,
    'principal_amount': principalAmount,
    'interest_rate': interestRate,
    'interest_method': interestMethod,
    'term_months': termMonths,
    'start_date': startDate.toIso8601String(),
    'end_date': endDate?.toIso8601String(),
    'outstanding_amount': outstandingAmount,
    'early_payment_fee_rate': earlyPaymentFeeRate,
    'status': status,
    'created_at': createdAt?.toIso8601String(),
    'updated_at': updatedAt?.toIso8601String(),
  };

  /// Danh mục các tổ chức tín dụng / ngân hàng chuẩn hóa
  static const List<String> standardBanks = [
    'Vietcombank',
    'Techcombank',
    'BIDV',
    'VietinBank',
    'MBBank',
    'VPBank',
    'TPBank',
    'ACB',
    'Khác/Tổ chức tín dụng',
  ];

  /// Danh mục các loại khoản vay
  static const Map<String, String> loanTypeLabels = {
    'MORTGAGE': 'Vay thế chấp / Bất động sản',
    'CAR': 'Vay mua ô tô',
    'CONSUMER': 'Vay tiêu dùng / Tín chấp',
    'CREDIT_CARD': 'Thẻ tín dụng',
    'OTHER': 'Khoản vay khác',
  };

  /// Bảng lãi suất tham chiếu cơ sở (Benchmark Interest Rates %/năm) theo Ngân hàng & Loại vay
  static const Map<String, Map<String, double>> benchmarkRates = {
    'Techcombank': {
      'MORTGAGE': 8.5,
      'CAR': 9.2,
      'CONSUMER': 13.5,
      'CREDIT_CARD': 26.0,
      'OTHER': 10.0,
    },
    'Vietcombank': {
      'MORTGAGE': 7.9,
      'CAR': 8.5,
      'CONSUMER': 11.5,
      'CREDIT_CARD': 18.0,
      'OTHER': 9.5,
    },
    'BIDV': {
      'MORTGAGE': 7.8,
      'CAR': 8.2,
      'CONSUMER': 11.0,
      'CREDIT_CARD': 18.0,
      'OTHER': 9.5,
    },
    'VietinBank': {
      'MORTGAGE': 8.0,
      'CAR': 8.5,
      'CONSUMER': 11.5,
      'CREDIT_CARD': 18.5,
      'OTHER': 9.8,
    },
    'MBBank': {
      'MORTGAGE': 8.5,
      'CAR': 9.0,
      'CONSUMER': 12.5,
      'CREDIT_CARD': 22.0,
      'OTHER': 10.5,
    },
    'VPBank': {
      'MORTGAGE': 9.5,
      'CAR': 10.5,
      'CONSUMER': 14.0,
      'CREDIT_CARD': 28.0,
      'OTHER': 12.0,
    },
    'TPBank': {
      'MORTGAGE': 8.8,
      'CAR': 9.5,
      'CONSUMER': 13.0,
      'CREDIT_CARD': 25.0,
      'OTHER': 11.0,
    },
    'ACB': {
      'MORTGAGE': 8.2,
      'CAR': 8.9,
      'CONSUMER': 12.0,
      'CREDIT_CARD': 23.0,
      'OTHER': 10.5,
    },
    'Khác/Tổ chức tín dụng': {
      'MORTGAGE': 9.0,
      'CAR': 10.0,
      'CONSUMER': 15.0,
      'CREDIT_CARD': 25.0,
      'OTHER': 12.0,
    },
  };

  /// Lấy mức lãi suất cơ sở tham chiếu theo ngân hàng và loại khoản vay
  static double getBenchmarkRate(String bank, String loanType) {
    final bankRates =
        benchmarkRates[bank] ?? benchmarkRates['Khác/Tổ chức tín dụng']!;
    return bankRates[loanType] ?? bankRates['OTHER'] ?? 10.0;
  }
}
