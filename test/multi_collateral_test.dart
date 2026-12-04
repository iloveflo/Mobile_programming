import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_first_app/controllers/loan_controller.dart';
import 'package:my_first_app/models/collateral_model.dart';
import 'package:my_first_app/models/loan_model.dart';
import 'package:my_first_app/repositories/interfaces/loan_repository.dart';
import 'package:my_first_app/screens/loans/loan_form_screen.dart';
import 'package:my_first_app/service_locator.dart';

class _MultiCollateralStubRepo implements LoanRepository {
  Map<String, dynamic>? lastCreatedLoanPayload;

  final List<CollateralModel> stubCollaterals = const [
    CollateralModel(
      id: 101,
      userId: 1,
      name: 'Nhà phố Sunrise Q7',
      type: 'REAL_ESTATE',
      value: 1000000000,
      legalDocumentUrl: 'legal-documents/1/house.jpg',
      maxLtvRatio: 0.80,
      totalSecuredDebt: 0,
      remainingCollateralCapacity: 800000000,
    ),
    CollateralModel(
      id: 102,
      userId: 1,
      name: 'Ô tô VinFast VF8',
      type: 'VEHICLE',
      value: 500000000,
      legalDocumentUrl: 'legal-documents/1/car.jpg',
      maxLtvRatio: 0.70,
      totalSecuredDebt: 0,
      remainingCollateralCapacity: 350000000,
    ),
    CollateralModel(
      id: 103,
      userId: 1,
      name: 'Tài sản chưa thẩm định',
      type: 'REAL_ESTATE',
      value: 900000000,
      legalDocumentUrl: null,
      maxLtvRatio: 0.80,
      totalSecuredDebt: 0,
      remainingCollateralCapacity: 720000000,
    ),
    CollateralModel(
      id: 104,
      userId: 1,
      name: 'Tài sản đã hết hạn mức',
      type: 'SAVINGS',
      value: 100000000,
      legalDocumentUrl: 'legal-documents/1/full.jpg',
      maxLtvRatio: 0.95,
      totalSecuredDebt: 95000000,
      remainingCollateralCapacity: 0,
    ),
  ];

  @override
  Future<List<CollateralModel>> getCollaterals({String? loanId}) async =>
      stubCollaterals;

  @override
  Future<List<CollateralModel>> getCollateralsByLoan(String loanId) async =>
      const [];

  @override
  Future<List<LoanModel>> getLoans({
    String? keyword,
    LoanStatus? status,
    String? lender,
  }) async => const [];

  @override
  Future<LoanModel> createLoan(Map<String, dynamic> loanData) async {
    lastCreatedLoanPayload = Map<String, dynamic>.from(loanData);
    return LoanModel(
      id: 999,
      userId: 1,
      loanTypeId: 2,
      loanType: 'MORTGAGE',
      name: loanData['loan_name']?.toString() ?? 'Khoản vay',
      lender: loanData['lender_name']?.toString() ?? 'Techcombank',
      principalAmount: (loanData['principal_amount'] as num).toDouble(),
      interestRate: (loanData['interest_rate'] as num).toDouble(),
      interestMethod: 'REDUCING_BALANCE',
      termMonths: (loanData['term_months'] as num).toInt(),
      startDate: DateTime(2030, 1, 1),
      endDate: DateTime(2035, 1, 1),
      outstandingAmount: (loanData['principal_amount'] as num).toDouble(),
      earlyPaymentFeeRate: 0.02,
      status: 'ACTIVE',
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  setUpAll(() async {
    await resetServiceLocator(dispose: false);
    setupServiceLocator();
  });

  testWidgets(
    'LoanFormScreen cho phép chọn nhiều tài sản bảo đảm và gửi mảng collateral_ids',
    (tester) async {
      tester.view.physicalSize = const Size(800, 1800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final stubRepo = _MultiCollateralStubRepo();
      final loanController = LoanController(stubRepo);
      await sl.unregister<LoanController>();
      sl.registerSingleton<LoanController>(loanController);

      await tester.pumpWidget(const MaterialApp(home: LoanFormScreen()));
      await tester.pumpAndSettle();

      expect(find.text('Tài sản chưa thẩm định'), findsNothing);
      expect(find.text('Tài sản đã hết hạn mức'), findsNothing);

      // Nhập khoản vay 1.000.000.000 đ (1 TSĐ không đủ, cần gộp 2 TSĐ)
      final textFields = find.byType(TextFormField);
      await tester.enterText(textFields.at(0), 'Khoản vay 2 TSBĐ');
      await tester.enterText(textFields.at(1), '1000000000');
      await tester.pumpAndSettle();

      // Chọn cả 2 tài sản bảo đảm
      await tester.ensureVisible(find.text('Nhà phố Sunrise Q7'));
      await tester.tap(find.text('Nhà phố Sunrise Q7'));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Ô tô VinFast VF8'));
      await tester.tap(find.text('Ô tô VinFast VF8'));
      await tester.pumpAndSettle();

      expect(find.text('Đã chọn 2 tài sản bảo đảm'), findsOneWidget);
      expect(find.textContaining('1.150.000.000 đ'), findsWidgets);
      expect(
        find.text('Còn dư sau khoản vay này: 150.000.000 đ'),
        findsOneWidget,
      );
      expect(find.byIcon(Icons.visibility_outlined), findsNWidgets(2));

      final submitBtn = find.text('Tạo khoản vay mới');
      await tester.ensureVisible(submitBtn);
      await tester.tap(submitBtn);
      await tester.pumpAndSettle();

      expect(stubRepo.lastCreatedLoanPayload, isNotNull);
      expect(stubRepo.lastCreatedLoanPayload!['collateral_ids'], [101, 102]);
    },
  );

  testWidgets(
    'Không cho chọn thêm tài sản thứ 2 khi tài sản đầu tiên đã đủ hạn mức khoản vay',
    (tester) async {
      tester.view.physicalSize = const Size(800, 1800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final stubRepo = _MultiCollateralStubRepo();
      final loanController = LoanController(stubRepo);
      await sl.unregister<LoanController>();
      sl.registerSingleton<LoanController>(loanController);

      await tester.pumpWidget(const MaterialApp(home: LoanFormScreen()));
      await tester.pumpAndSettle();

      // Nhập khoản vay 100.000.000 đ -> Nhà phố (hạn mức 800tr) đã dư sức bảo đảm
      final textFields = find.byType(TextFormField);
      await tester.enterText(textFields.at(1), '100000000');
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Nhà phố Sunrise Q7'));
      await tester.tap(find.text('Nhà phố Sunrise Q7'));
      await tester.pumpAndSettle();

      expect(
        find.text('Còn dư sau khoản vay này: 700.000.000 đ'),
        findsOneWidget,
      );
      expect(find.text('Đã đủ hạn mức cho khoản vay này'), findsOneWidget);

      // Bấm chọn thêm Ô tô -> không được thêm vào danh sách chọn
      await tester.ensureVisible(find.text('Ô tô VinFast VF8'));
      await tester.tap(find.text('Ô tô VinFast VF8'));
      await tester.pumpAndSettle();

      expect(find.text('Đã chọn 1 tài sản bảo đảm'), findsOneWidget);
    },
  );

  testWidgets(
    'Ẩn tài sản đã thế chấp hết hạn mức (kể cả dư < 1 đ) khi thêm khoản vay mới và không auto-select từ prefilled OCR',
    (tester) async {
      tester.view.physicalSize = const Size(800, 1800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final exhaustedRepo = _ExhaustedCollateralStubRepo();
      final loanController = LoanController(exhaustedRepo);
      await sl.unregister<LoanController>();
      sl.registerSingleton<LoanController>(loanController);

      await tester.pumpWidget(
        const MaterialApp(
          home: LoanFormScreen(
            prefilledData: {
              'matched_collateral_id': 201,
              'collateral_hint': 'Ô tô VinFast VF8 Plus 2024',
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Ô tô VinFast VF8 Plus 2024'), findsNothing);
      expect(find.text('Tài sản dư lẻ < 1đ'), findsNothing);
      expect(find.text('Khả dụng: 0 đ'), findsNothing);
      expect(find.text('Không còn tài sản bảo đảm khả dụng'), findsOneWidget);
    },
  );

  testWidgets(
    'Khi chỉnh sửa khoản vay đang thế chấp hết hạn mức, vẫn hiển thị tài sản đã gắn với khoản vay đó',
    (tester) async {
      tester.view.physicalSize = const Size(800, 1800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final exhaustedRepo = _ExhaustedCollateralStubRepo();
      final loanController = LoanController(exhaustedRepo);
      await sl.unregister<LoanController>();
      sl.registerSingleton<LoanController>(loanController);

      final editingLoan = LoanModel(
        id: 501,
        userId: 1,
        loanTypeId: 3,
        loanType: 'CAR',
        name: 'Vay mua xe VF8 Plus',
        lender: 'Techcombank',
        principalAmount: 525000000,
        interestRate: 8.5,
        interestMethod: 'REDUCING_BALANCE',
        termMonths: 24,
        startDate: DateTime(2026, 1, 1),
        endDate: DateTime(2028, 1, 1),
        outstandingAmount: 525000000,
        earlyPaymentFeeRate: 0.02,
        status: 'ACTIVE',
      );

      await tester.pumpWidget(
        MaterialApp(home: LoanFormScreen(initialLoan: editingLoan)),
      );
      await tester.pumpAndSettle();

      expect(find.text('Ô tô VinFast VF8 Plus 2024'), findsOneWidget);
    },
  );
}

class _ExhaustedCollateralStubRepo extends _MultiCollateralStubRepo {
  static const _exhaustedAssets = [
    CollateralModel(
      id: 201,
      userId: 1,
      name: 'Ô tô VinFast VF8 Plus 2024',
      type: 'VEHICLE',
      value: 750000000,
      legalDocumentUrl: 'legal-documents/1/vf8.jpg',
      maxLtvRatio: 0.70,
      totalSecuredDebt: 525000000,
      remainingCollateralCapacity: 0,
      linkedLoanIds: ['501'],
    ),
    CollateralModel(
      id: 202,
      userId: 1,
      name: 'Tài sản dư lẻ < 1đ',
      type: 'VEHICLE',
      value: 750000000,
      legalDocumentUrl: 'legal-documents/1/vf8_2.jpg',
      maxLtvRatio: 0.70,
      totalSecuredDebt: 524999999.99,
      remainingCollateralCapacity: 0.01,
      linkedLoanIds: ['502'],
    ),
  ];

  @override
  Future<List<CollateralModel>> getCollaterals({String? loanId}) async {
    if (loanId == '501') {
      return [_exhaustedAssets.first];
    }
    return _exhaustedAssets;
  }
}
