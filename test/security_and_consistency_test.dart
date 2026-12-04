import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_first_app/controllers/auth_controller.dart';
import 'package:my_first_app/controllers/credit_profile_controller.dart';
import 'package:my_first_app/controllers/credit_report_controller.dart';
import 'package:my_first_app/controllers/debt_strategy_controller.dart';
import 'package:my_first_app/controllers/loan_controller.dart';
import 'package:my_first_app/controllers/payment_schedule_controller.dart';
import 'package:my_first_app/controllers/simulation_controller.dart';
import 'package:my_first_app/core/network/api_client.dart';
import 'package:my_first_app/models/credit_report_model.dart';
import 'package:my_first_app/models/user_model.dart';
import 'package:my_first_app/repositories/mock/mock_auth_repository.dart';
import 'package:my_first_app/repositories/mock/mock_credit_profile_repository.dart';
import 'package:my_first_app/repositories/mock/mock_credit_report_repository.dart';
import 'package:my_first_app/repositories/mock/mock_debt_strategy_repository.dart';
import 'package:my_first_app/repositories/mock/mock_loan_repository.dart';
import 'package:my_first_app/repositories/mock/mock_payment_schedule_repository.dart';
import 'package:my_first_app/repositories/mock/mock_simulation_repository.dart';
import 'package:my_first_app/repositories/remote/api_debt_strategy_repository.dart';
import 'package:my_first_app/service_locator.dart';
import 'package:my_first_app/widgets/credit_report/credit_report_detail_view.dart';
import 'package:my_first_app/widgets/home/home_hero_card.dart';

class _StubStatusApiClient extends ApiClient {
  final int statusCode;
  final String message;

  _StubStatusApiClient({required this.statusCode, required this.message})
    : super(baseUrl: 'https://example.test/api/v1');

  @override
  Future<dynamic> get(
    String endpoint, {
    Map<String, String>? headers,
    Map<String, dynamic>? queryParams,
  }) async {
    throw ApiException(statusCode: statusCode, message: message);
  }
}

void main() {
  group('Security & Consistency Fixes', () {
    tearDown(() async {
      await sl.reset();
    });

    test('UserModel.toJson does not expose password_hash or token', () {
      const user = UserModel(
        userId: 42,
        fullName: 'Nguyen Van A',
        email: 'a@example.com',
        phone: '0901234567',
        passwordHash: 'secret_hash_should_not_serialize',
        token: 'jwt_secret_should_not_serialize',
        cicScore: 790,
      );

      final json = user.toJson();
      expect(json.containsKey('password_hash'), isFalse);
      expect(json.containsKey('token'), isFalse);
      expect(json['user_id'], 42);
      expect(json['cic_score'], 790);
    });

    test(
      'AuthController.logout clears pending state and all dependent controllers',
      () async {
        await sl.reset();
        final mockLoanRepo = MockLoanRepository();
        final authCtrl = AuthController(MockAuthRepository());
        final loanCtrl = LoanController(mockLoanRepo);
        final creditProfileCtrl = CreditProfileController(
          MockCreditProfileRepository(),
          mockLoanRepo,
        );
        final creditReportCtrl = CreditReportController(
          MockCreditReportRepository(),
        );
        final debtCtrl = DebtStrategyController(
          MockDebtStrategyRepository(),
          mockLoanRepo,
        );
        final schedCtrl = PaymentScheduleController(
          MockPaymentScheduleRepository(),
        );
        final simCtrl = SimulationController(
          MockSimulationRepository(),
          mockLoanRepo,
        );

        sl.registerSingleton<AuthController>(authCtrl);
        sl.registerSingleton<LoanController>(loanCtrl);
        sl.registerSingleton<CreditProfileController>(creditProfileCtrl);
        sl.registerSingleton<CreditReportController>(creditReportCtrl);
        sl.registerSingleton<DebtStrategyController>(debtCtrl);
        sl.registerSingleton<PaymentScheduleController>(schedCtrl);
        sl.registerSingleton<SimulationController>(simCtrl);

        await loanCtrl.fetchLoans();
        await creditReportCtrl.loadReports(userId: 1);
        await schedCtrl.loadSchedules(userId: 1);
        expect(loanCtrl.allLoans, isNotEmpty);
        expect(creditReportCtrl.reports, isNotEmpty);
        expect(schedCtrl.schedules, isNotEmpty);

        authCtrl.setPendingVerification(
          fullName: 'Pending User',
          email: 'pending@example.com',
          phone: '0987654321',
          flow: OtpFlow.register,
        );

        await authCtrl.logout();

        expect(authCtrl.currentUser, isNull);
        expect(authCtrl.pendingEmail, isNull);
        expect(authCtrl.pendingPhone, isNull);
        expect(authCtrl.pendingFullName, isNull);
        expect(authCtrl.pendingFlow, isNull);
        expect(loanCtrl.allLoans, isEmpty);
        expect(loanCtrl.loans, isEmpty);
        expect(creditReportCtrl.reports, isEmpty);
        expect(schedCtrl.schedules, isEmpty);
        expect(schedCtrl.notifications, isEmpty);
        expect(debtCtrl.validLoans, isEmpty);
        expect(simCtrl.validLoans, isEmpty);
      },
    );

    test(
      'ApiDebtStrategyRepository.getActiveStrategy returns null on 404 and rethrows 500',
      () async {
        final repo404 = ApiDebtStrategyRepository(
          client: _StubStatusApiClient(statusCode: 404, message: 'Not found'),
        );
        expect(await repo404.getActiveStrategy(userId: 1), isNull);

        final repo500 = ApiDebtStrategyRepository(
          client: _StubStatusApiClient(
            statusCode: 500,
            message: 'Internal error',
          ),
        );
        expect(
          () => repo500.getActiveStrategy(userId: 1),
          throwsA(isA<Exception>()),
        );
      },
    );

    testWidgets('HomeHeroCard displays accurate tier label for cicScore', (
      tester,
    ) async {
      final loanCtrl = LoanController(MockLoanRepository());
      final hidden = ValueNotifier<bool>(false);
      addTearDown(hidden.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: HomeHeroCard(
              loanController: loanCtrl,
              user: const UserModel(
                userId: 1,
                fullName: 'Test User',
                email: 'test@example.com',
                passwordHash: 'hash',
                cicScore: 420,
              ),
              isBalanceHidden: hidden,
              onPlanDebt: () {},
              onViewCashflow: () {},
            ),
          ),
        ),
      );

      expect(find.text('420 • Cần cải thiện'), findsOneWidget);
      expect(find.text('420 • Rất tốt'), findsNothing);
    });

    testWidgets(
      'CreditReportDetailView evaluates LTV and DTI thresholds accurately',
      (tester) async {
        final report = CreditReportModel(
          id: 1,
          userId: 1,
          reportPeriod: '2026-12',
          creditScore: 610,
          dtiRatio: 0.42,
          ltvRatio: 0.90,
          creditUtilization: 0.25,
          onTimePaymentRate: 0.95,
          riskLevel: 'HIGH',
          totalDebt: 900000000,
          overdueAmount: 0,
          generatedAt: DateTime(2026, 12, 1),
        );

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(body: CreditReportDetailView(report: report)),
          ),
        );

        expect(find.text('Cần lưu ý'), findsOneWidget);
        expect(find.text('Rủi ro cao'), findsOneWidget);
        expect(find.text('Hợp lệ'), findsNothing);
      },
    );
  });
}
