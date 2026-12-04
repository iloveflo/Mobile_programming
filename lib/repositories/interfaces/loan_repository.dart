import '../../models/collateral_model.dart';
import '../../models/loan_document_model.dart';
import '../../models/loan_model.dart';

/// Hợp đồng giao diện cho Kho lưu trữ dữ liệu Khoản vay (LoanRepository)
abstract class LoanRepository {
  /// Lấy danh sách các khoản vay theo bộ lọc tìm kiếm
  Future<List<LoanModel>> getLoans({
    String? keyword,
    LoanStatus? status,
    String? lender,
  });

  /// Lấy thông tin chi tiết một khoản vay cụ thể theo ID
  Future<LoanModel> getLoanDetail(String loanId);

  /// Tạo mới một khoản vay
  Future<LoanModel> createLoan(Map<String, dynamic> loanData);

  /// Cập nhật thông tin khoản vay hiện tại
  Future<LoanModel> updateLoan(String loanId, Map<String, dynamic> loanData);

  /// Xóa hoặc đóng khoản vay (softDelete = true chuyển trạng thái sang CLOSED)
  Future<void> deleteLoan(String loanId, {bool softDelete = true});

  /// Lấy danh sách tài sản bảo đảm gắn với khoản vay
  Future<List<CollateralModel>> getCollateralsByLoan(String loanId);

  /// Lấy tất cả tài sản bảo đảm của người dùng hiện tại (hoặc theo khoản vay nếu có loanId)
  Future<List<CollateralModel>> getCollaterals({String? loanId});

  /// Gửi ảnh chứng từ tài sản sang Backend để bên thứ 3 (Gemini) thẩm định
  Future<CollateralAppraisalResult> appraiseCollateral({
    required String assetType,
    required String legalDocumentUrl,
  });

  /// Thêm mới tài sản bảo đảm (bắt buộc gắn appraisal_id đã được thẩm định)
  Future<CollateralModel> addCollateral(Map<String, dynamic> collateralData);

  /// Xóa tài sản bảo đảm (và xóa kèm giấy tờ R2 nếu không vướng khoản vay)
  Future<void> deleteCollateral(int assetId);

  /// Quét OCR tài liệu/hợp đồng vay từ ảnh chụp
  Future<Map<String, dynamic>> scanDocumentOcr(String imagePath);

  /// Gửi ảnh hợp đồng tín dụng đã tải lên R2 sang Backend (Gemini) để bóc tách & kiểm tra trùng lặp
  Future<Map<String, dynamic>> scanContractWithAi({
    required String contractFileKey,
    String documentCategory = 'LOAN_CONTRACT',
  });

  /// Lấy danh sách hồ sơ tài liệu lưu trữ của hợp đồng vay trên Cloudflare R2
  Future<List<LoanDocumentModel>> getLoanDocuments(String loanId);

  /// Lấy tổng hợp LTV toàn danh mục từ Backend (Single Source of Truth)
  Future<Map<String, dynamic>?> getPortfolioLtvSummary();
}
