import 'package:flutter_test/flutter_test.dart';
import 'package:my_first_app/controllers/loan_controller.dart';
import 'package:my_first_app/core/network/api_client.dart';
import 'package:my_first_app/repositories/mock/mock_loan_repository.dart';
import 'package:my_first_app/repositories/remote/api_loan_repository.dart';

class _FakeContractOcrApiClient extends ApiClient {
  final List<Map<String, dynamic>> requests = [];

  _FakeContractOcrApiClient() : super(baseUrl: 'https://example.test');

  @override
  Future<dynamic> post(
    String endpoint, {
    dynamic body,
    Map<String, String>? headers,
    Duration? timeout,
  }) async {
    requests.add({
      'endpoint': endpoint,
      'body': body is Map ? Map<String, dynamic>.from(body) : body,
    });

    if (endpoint == '/api/loans/ocr-scan') {
      return {
        'success': true,
        'data': {
          'document_category': 'LOAN_CONTRACT',
          'contract_number': 'HD-MB/2026-388',
          'borrower_name': 'NGUYỄN VĂN BÌNH',
          'borrower_id_card': '034205014023',
          'lender_name': 'MBBank',
          'loan_type': 'CAR',
          'loan_name': 'Vay mua ô tô VinFast VF8 Plus',
          'principal_amount': 500000000,
          'interest_rate': 8.5,
          'tenor_months': 60,
          'start_date': '20/10/2026',
          'collateral_hint': 'Ô tô VinFast VF8 Plus BKS 17A-388.99',
          'contract_file_key': 'contracts/1/hd_mb_388.jpg',
          'file_hash': 'abc123hash',
          'matched_collateral_id': '42',
          'matched_collateral_name':
              'Ô tô VinFast VF8 Plus 2024 – BKS 17A-388.99',
          'ocr_provider': 'GEMINI_3_5_FLASH_LITE',
          'confidence_score': 0.98,
        },
      };
    }

    return {'success': false};
  }
}

void main() {
  group('3rd-Party Loan Contract OCR Flow (Flutter)', () {
    test(
      'LoanController.scanContractWithAi calls /api/loans/ocr-scan and returns matched collateral + contract_number',
      () async {
        final fakeClient = _FakeContractOcrApiClient();
        final repo = ApiLoanRepository(client: fakeClient);
        final ctrl = LoanController(repo);

        final res = await ctrl.scanContractWithAi(
          contractFileKey: 'contracts/1/hd_mb_388.jpg',
          documentCategory: 'LOAN_CONTRACT',
        );

        expect(res, isNotNull);
        expect(res!['contract_number'], 'HD-MB/2026-388');
        expect(res['lender_name'], 'MBBank');
        expect(res['loan_type'], 'CAR');
        expect(res['principal_amount'], 500000000);
        expect(res['matched_collateral_id'], '42');
        expect(res['file_hash'], 'abc123hash');

        expect(fakeClient.requests.single['endpoint'], '/api/loans/ocr-scan');
        expect(
          fakeClient.requests.single['body']['contract_file_key'],
          'contracts/1/hd_mb_388.jpg',
        );
      },
    );

    test(
      'MockLoanRepository.scanContractWithAi returns structured contract fields',
      () async {
        final repo = MockLoanRepository();
        final ctrl = LoanController(repo);

        final res = await ctrl.scanContractWithAi(
          contractFileKey: 'contracts/1/sample.jpg',
        );
        expect(res, isNotNull);
        expect(res!['contract_number'], 'HD-VCB/2026-1122');
        expect(res['ocr_provider'], 'GEMINI_3_5_FLASH_LITE');
      },
    );
  });
}
