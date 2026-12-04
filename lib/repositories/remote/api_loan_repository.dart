import 'dart:async';
import 'dart:io';

import '../../core/network/api_client.dart';
import '../../models/collateral_model.dart';
import '../../models/loan_document_model.dart';
import '../../models/loan_model.dart';
import '../interfaces/loan_repository.dart';

/// Triển khai thực tế của LoanRepository kết nối qua RESTful API
class ApiLoanRepository implements LoanRepository {
  final ApiClient client;

  ApiLoanRepository({required this.client});

  /// Phương thức bọc cuộc gọi API để chuẩn hóa và chuyển đổi mã lỗi HTTP sang thông điệp rõ ràng
  Future<T> _handleApiCall<T>(Future<dynamic> Function() request) async {
    try {
      final response = await request();
      return response as T;
    } on ApiException catch (e) {
      if (e.statusCode == 401) {
        throw Exception(
          'Phiên đăng nhập đã hết hạn hoặc không hợp lệ. Vui lòng đăng nhập lại.',
        );
      }
      if (e.statusCode == 404) {
        throw Exception(
          'Không tìm thấy thông tin khoản vay hoặc tài sản được yêu cầu.',
        );
      }
      if (e.statusCode == 400 || e.statusCode == 422) {
        throw Exception(e.message);
      }
      if ((e.statusCode == 502 || e.statusCode == 503 || e.statusCode == 504) &&
          e.message.trim().isNotEmpty) {
        throw Exception(e.message);
      }
      if (e.statusCode >= 500) {
        throw Exception(
          'Máy chủ FinCredit đang bận xử lý. Vui lòng thử lại sau giây lát.',
        );
      }
      throw Exception(e.message);
    } on SocketException catch (_) {
      throw Exception(
        'Không thể kết nối máy chủ. Vui lòng kiểm tra kết nối mạng Wifi/4G.',
      );
    } on TimeoutException catch (_) {
      throw Exception('Yêu cầu đã quá thời gian phản hồi. Vui lòng thử lại.');
    } catch (e) {
      throw Exception(e.toString().replaceAll('Exception: ', ''));
    }
  }

  @override
  Future<List<LoanModel>> getLoans({
    String? keyword,
    LoanStatus? status,
    String? lender,
  }) async {
    final queryParams = <String, String>{};
    if (keyword != null && keyword.isNotEmpty) {
      queryParams['keyword'] = keyword;
    }
    if (status != null && status != LoanStatus.all) {
      queryParams['status'] = status.name.toUpperCase();
    }
    if (lender != null && lender.isNotEmpty) {
      queryParams['lender'] = lender;
    }

    final response = await _handleApiCall<dynamic>(
      () => client.get(
        '/api/loans',
        queryParams: queryParams.isNotEmpty ? queryParams : null,
      ),
    );

    final list = response is List
        ? response
        : (response is Map<String, dynamic>
              ? (response['data'] as List? ?? [])
              : []);

    return list
        .map(
          (item) => LoanModel.fromJson(Map<String, dynamic>.from(item as Map)),
        )
        .toList();
  }

  @override
  Future<LoanModel> getLoanDetail(String loanId) async {
    final response = await _handleApiCall<dynamic>(
      () => client.get('/api/loans/$loanId'),
    );
    final data = response is Map<String, dynamic>
        ? (response['data'] ?? response)
        : response;
    return LoanModel.fromJson(Map<String, dynamic>.from(data as Map));
  }

  @override
  Future<LoanModel> createLoan(Map<String, dynamic> loanData) async {
    final response = await _handleApiCall<dynamic>(
      () => client.post('/api/loans', body: loanData),
    );
    final data = response is Map<String, dynamic>
        ? (response['data'] ?? response)
        : response;
    return LoanModel.fromJson(Map<String, dynamic>.from(data as Map));
  }

  @override
  Future<LoanModel> updateLoan(
    String loanId,
    Map<String, dynamic> loanData,
  ) async {
    // RESTful chuẩn sử dụng PUT để cập nhật toàn bộ hoặc một phần hợp đồng
    final response = await _handleApiCall<dynamic>(
      () => client.put('/api/loans/$loanId', body: loanData),
    );
    final data = response is Map<String, dynamic>
        ? (response['data'] ?? response)
        : response;
    return LoanModel.fromJson(Map<String, dynamic>.from(data as Map));
  }

  @override
  Future<void> deleteLoan(String loanId, {bool softDelete = true}) async {
    await _handleApiCall<dynamic>(
      () => client.delete(
        '/api/loans/$loanId',
        body: {'soft_delete': softDelete},
      ),
    );
  }

  @override
  Future<List<CollateralModel>> getCollateralsByLoan(String loanId) async {
    return getCollaterals(loanId: loanId);
  }

  @override
  Future<List<CollateralModel>> getCollaterals({String? loanId}) async {
    final response = await _handleApiCall<dynamic>(
      () => client.get(
        '/api/collaterals',
        queryParams: loanId != null ? {'loan_id': loanId} : null,
      ),
    );
    final list = response is List
        ? response
        : (response is Map<String, dynamic>
              ? (response['data'] as List? ?? [])
              : []);

    return list
        .map(
          (item) =>
              CollateralModel.fromJson(Map<String, dynamic>.from(item as Map)),
        )
        .toList();
  }

  @override
  Future<CollateralAppraisalResult> appraiseCollateral({
    required String assetType,
    required String legalDocumentUrl,
  }) async {
    final response = await _handleApiCall<dynamic>(
      () => client.post(
        '/api/collaterals/appraise',
        body: {'asset_type': assetType, 'legal_document_url': legalDocumentUrl},
        timeout: const Duration(seconds: 85),
      ),
    );
    final data = response is Map<String, dynamic>
        ? (response['data'] ?? response)
        : response;
    return CollateralAppraisalResult.fromJson(
      Map<String, dynamic>.from(data as Map),
    );
  }

  @override
  Future<CollateralModel> addCollateral(
    Map<String, dynamic> collateralData,
  ) async {
    final appraisalId = collateralData['appraisal_id']?.toString();
    final body = (appraisalId != null && appraisalId.isNotEmpty)
        ? <String, dynamic>{
            'appraisal_id': appraisalId,
            if (collateralData['loan_id'] != null)
              'loan_id': collateralData['loan_id'],
            if (collateralData['description'] != null)
              'description': collateralData['description'],
            if (collateralData['image_url'] != null)
              'image_url': collateralData['image_url'],
          }
        : <String, dynamic>{
            ...collateralData,
            'asset_name':
                collateralData['asset_name'] ?? collateralData['name'] ?? '',
            'asset_type':
                collateralData['asset_type'] ??
                collateralData['type'] ??
                'OTHER',
            'estimated_value':
                collateralData['estimated_value'] ?? collateralData['value'],
          };
    final response = await _handleApiCall<dynamic>(
      () => client.post('/api/collaterals', body: body),
    );
    final data = response is Map<String, dynamic>
        ? (response['data'] ?? response)
        : response;
    return CollateralModel.fromJson(Map<String, dynamic>.from(data as Map));
  }

  @override
  Future<void> deleteCollateral(int assetId) async {
    await _handleApiCall<dynamic>(
      () => client.delete('/api/collaterals/$assetId'),
    );
  }

  @override
  Future<Map<String, dynamic>> scanContractWithAi({
    required String contractFileKey,
    String documentCategory = 'LOAN_CONTRACT',
  }) async {
    final response = await _handleApiCall<dynamic>(
      () => client.post(
        '/api/loans/ocr-scan',
        body: {
          'contract_file_key': contractFileKey,
          'document_category': documentCategory,
        },
        timeout: const Duration(seconds: 85),
      ),
    );
    if (response is Map<String, dynamic>) {
      final data = response['data'];
      if (data is Map<String, dynamic>) return data;
      return response;
    }
    return {};
  }

  @override
  Future<Map<String, dynamic>> scanDocumentOcr(String imagePath) async {
    final response = await _handleApiCall<dynamic>(
      () => client.post(
        '/api/loans/ocr-scan',
        body: {'image_path': imagePath},
        timeout: const Duration(seconds: 85),
      ),
    );
    if (response is Map<String, dynamic>) {
      return response;
    }
    return <String, dynamic>{};
  }

  @override
  Future<List<LoanDocumentModel>> getLoanDocuments(String loanId) async {
    final response = await _handleApiCall<dynamic>(
      () => client.get('/api/loans/$loanId/documents'),
    );

    final list = response is List
        ? response
        : (response is Map<String, dynamic>
              ? (response['data'] as List? ??
                    response['documents'] as List? ??
                    [])
              : []);

    return list
        .map(
          (item) => LoanDocumentModel.fromJson(
            Map<String, dynamic>.from(item as Map),
          ),
        )
        .toList();
  }

  @override
  Future<Map<String, dynamic>?> getPortfolioLtvSummary() async {
    final response = await _handleApiCall<dynamic>(
      () => client.get('/api/loans/ltv-summary'),
    );
    if (response is Map<String, dynamic>) {
      final data = response['data'];
      if (data is Map) return Map<String, dynamic>.from(data);
      return response;
    }
    if (response is Map) return Map<String, dynamic>.from(response);
    return null;
  }
}
