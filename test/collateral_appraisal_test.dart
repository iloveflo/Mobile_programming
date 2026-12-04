import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:my_first_app/controllers/loan_controller.dart';
import 'package:my_first_app/core/network/api_client.dart';
import 'package:my_first_app/models/collateral_model.dart';
import 'package:my_first_app/models/storage_upload_model.dart';
import 'package:my_first_app/repositories/interfaces/storage_repository.dart';
import 'package:my_first_app/repositories/mock/mock_loan_repository.dart';
import 'package:my_first_app/repositories/remote/api_loan_repository.dart';
import 'package:my_first_app/services/image_upload_service.dart';

class _FakeAppraisalApiClient extends ApiClient {
  final List<Map<String, dynamic>> recordedRequests = [];

  _FakeAppraisalApiClient() : super(baseUrl: 'https://example.test');

  @override
  Future<dynamic> post(
    String endpoint, {
    dynamic body,
    Map<String, String>? headers,
    Duration? timeout,
  }) async {
    recordedRequests.add({
      'endpoint': endpoint,
      'body': body is Map ? Map<String, dynamic>.from(body) : body,
    });

    if (endpoint == '/api/collaterals/appraise') {
      return {
        'success': true,
        'data': {
          'appraisal_id': 'APR-GEMINI-999',
          'appraisal_provider': 'GEMINI_3_5_FLASH_LITE',
          'appraisal_status': 'APPROVED',
          'asset_type': 'SAVINGS',
          'asset_name': 'Sổ tiết kiệm FINBANK TK-8899001122',
          'appraised_value': 250000000,
          'max_ltv_ratio': 0.95,
          'certificate_number': 'TK-8899001122',
          'owner_id_card': '034205014023',
          'confidence_score': 0.96,
          'appraisal_summary': 'Sổ tiết kiệm hợp lệ.',
          'legal_document_url': 'legal-documents/1/savings.jpg',
        },
      };
    }

    if (endpoint == '/api/collaterals') {
      return {
        'success': true,
        'data': {
          'asset_id': 77,
          'user_id': 1,
          'asset_name': 'Sổ tiết kiệm FINBANK TK-8899001122',
          'asset_type': 'SAVINGS',
          'asset_value': 250000000,
          'certificate_number': 'TK-8899001122',
          'appraisal_provider': 'GEMINI_3_5_FLASH_LITE',
          'appraisal_reference_id': 'APR-GEMINI-999',
          'appraisal_status': 'APPROVED',
        },
      };
    }

    return {'success': false};
  }
}

void main() {
  group('3rd-Party Collateral Appraisal Flow (Flutter)', () {
    test('CollateralAppraisalResult.fromJson parses backend response', () {
      final result = CollateralAppraisalResult.fromJson({
        'appraisal_id': 'APR-123456',
        'appraisal_provider': 'GEMINI_3_5_FLASH_LITE',
        'appraisal_status': 'APPROVED',
        'asset_type': 'VEHICLE',
        'asset_name': 'Ô tô VinFast VF8 Plus 2024 – BKS 17A-388.99',
        'appraised_value': 750000000,
        'max_ltv_ratio': 0.7,
        'certificate_number': 'CT-2026/8899-FINVALUE',
        'owner_name': 'NGUYỄN VĂN BÌNH',
        'owner_id_card': '034205014023',
        'issuer_name': 'Công ty Thẩm định giá FINVALUE',
        'valuation_date': '2026-11-10',
        'confidence_score': 0.97,
        'appraisal_summary': 'Chứng thư thẩm định giá hợp lệ.',
        'legal_document_url': 'legal-documents/1/vf8.jpg',
      });

      expect(result.appraisalId, 'APR-123456');
      expect(result.appraisalProvider, 'GEMINI_3_5_FLASH_LITE');
      expect(result.appraisedValue, 750000000.0);
      expect(result.certificateNumber, 'CT-2026/8899-FINVALUE');
      expect(result.ownerIdCard, '034205014023');
    });

    test(
      'ApiLoanRepository.appraiseCollateral & addCollateral use appraisal_id without sending manual value',
      () async {
        final fakeClient = _FakeAppraisalApiClient();
        final repo = ApiLoanRepository(client: fakeClient);
        final ctrl = LoanController(repo);

        final appraisal = await ctrl.appraiseCollateral(
          assetType: 'SAVINGS',
          legalDocumentUrl: 'legal-documents/1/savings.jpg',
        );
        expect(appraisal, isNotNull);
        expect(appraisal!.appraisalId, 'APR-GEMINI-999');

        final saved = await ctrl.addCollateral(
          name: appraisal.assetName,
          type: appraisal.assetType,
          value: appraisal.appraisedValue,
          appraisalId: appraisal.appraisalId,
        );
        expect(saved, isTrue);
        expect(ctrl.collaterals.first.appraisalReferenceId, 'APR-GEMINI-999');

        final postCollateralReq = fakeClient.recordedRequests.last;
        expect(postCollateralReq['endpoint'], '/api/collaterals');
        final sentBody = postCollateralReq['body'] as Map<String, dynamic>;
        expect(sentBody['appraisal_id'], 'APR-GEMINI-999');
        expect(sentBody.containsKey('estimated_value'), isFalse);
      },
    );

    test(
      'MockLoanRepository rejects duplicate legalDocumentUrl and duplicate certificateNumber',
      () async {
        final repo = MockLoanRepository();
        final ctrl = LoanController(repo);

        final firstAppraisal = await ctrl.appraiseCollateral(
          assetType: 'VEHICLE',
          legalDocumentUrl: 'legal-documents/1/vf8.jpg',
        );
        expect(firstAppraisal, isNotNull);

        final saved = await ctrl.addCollateral(
          name: firstAppraisal!.assetName,
          type: firstAppraisal.assetType,
          value: firstAppraisal.appraisedValue,
          appraisalId: firstAppraisal.appraisalId,
        );
        expect(saved, isTrue);

        // Trùng ảnh chứng từ
        final dupImg = await ctrl.appraiseCollateral(
          assetType: 'VEHICLE',
          legalDocumentUrl: 'legal-documents/1/vf8.jpg',
        );
        expect(dupImg, isNull);
        expect(ctrl.errorMessage, contains('trùng lặp'));

        // Ảnh khác nhưng trùng số chứng từ VEHICLE
        final dupCert = await ctrl.appraiseCollateral(
          assetType: 'VEHICLE',
          legalDocumentUrl: 'legal-documents/1/vf8_other.jpg',
        );
        expect(dupCert, isNull);
        expect(ctrl.errorMessage, contains('CT-2026/8899-FINVALUE'));
      },
    );

    test(
      'ImageUploadService chuẩn hóa ảnh PNG sang JPEG đã nén và fallback an toàn khi lỗi nén',
      () async {
        final stubStorage = _StubStorageRepository();
        final compressedJpeg = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0]);
        final service = ImageUploadService(
          storageRepository: stubStorage,
          compressor: (_) async => compressedJpeg,
        );

        final pngXFile = XFile.fromData(
          Uint8List.fromList(List.filled(2048, 7)),
          name: 'document.png',
        );
        final res = await service.uploadPickedFile(
          pngXFile,
          folder: 'legal-documents',
          filePrefix: 'asset_doc',
        );

        expect(res.isSuccess, isTrue);
        expect(stubStorage.lastContentType, 'image/jpeg');
        expect(stubStorage.lastFileName, endsWith('.jpg'));
        expect(stubStorage.lastBytes, compressedJpeg);

        // Fallback về ảnh gốc nếu plugin nén báo lỗi
        final fallbackService = ImageUploadService(
          storageRepository: stubStorage,
          compressor: (_) async => throw Exception('Platform not supported'),
        );
        final originalBytes = Uint8List.fromList([1, 2, 3, 4, 5]);
        final tempDir = Directory.systemTemp.createTempSync('img_test_');
        addTearDown(() => tempDir.deleteSync(recursive: true));
        final tempFile = File('${tempDir.path}/photo.png')
          ..writeAsBytesSync(originalBytes);
        final fallbackFile = XFile(tempFile.path);
        final fallbackRes = await fallbackService.uploadPickedFile(
          fallbackFile,
          folder: 'legal-documents',
          filePrefix: 'asset_doc',
        );

        expect(fallbackRes.isSuccess, isTrue);
        expect(stubStorage.lastContentType, 'image/png');
        expect(stubStorage.lastFileName, endsWith('.png'));
        expect(stubStorage.lastBytes, originalBytes);
      },
    );
  });
}

class _StubStorageRepository implements StorageRepository {
  List<int>? lastBytes;
  String? lastFileName;
  String? lastContentType;

  @override
  Future<UploadResultModel> uploadImageFile({
    required List<int> bytes,
    required String folder,
    required String fileName,
    required String contentType,
    bool isPublic = false,
    Map<String, dynamic>? metadata,
  }) async {
    lastBytes = bytes;
    lastFileName = fileName;
    lastContentType = contentType;
    return UploadResultModel.success(
      fileKey: '$folder/1/$fileName',
      downloadUrl: 'https://example.test/$folder/1/$fileName',
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
