import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../controllers/auth_controller.dart';
import '../../controllers/loan_controller.dart';
import '../../models/collateral_model.dart';
import '../../repositories/interfaces/storage_repository.dart';
import '../../service_locator.dart';
import '../../services/image_upload_service.dart';
import '../widget.dart';

/// Modal BottomSheet thêm tài sản bảo đảm thông qua thẩm định bên thứ 3 (Gemini Vision qua Backend).
/// Không cho phép nhập tay giá trị hay thông tin tài sản.
class QuickAddCollateralSheet extends StatefulWidget {
  final LoanController loanController;
  final ValueChanged<CollateralModel> onCollateralAdded;
  final String? loanId;

  const QuickAddCollateralSheet({
    super.key,
    required this.loanController,
    required this.onCollateralAdded,
    this.loanId,
  });

  /// Phương thức hiển thị modal
  static Future<void> show(
    BuildContext context, {
    required LoanController loanController,
    required ValueChanged<CollateralModel> onCollateralAdded,
    String? loanId,
  }) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20.0)),
      ),
      builder: (ctx) => QuickAddCollateralSheet(
        loanController: loanController,
        onCollateralAdded: onCollateralAdded,
        loanId: loanId,
      ),
    );
  }

  @override
  State<QuickAddCollateralSheet> createState() =>
      _QuickAddCollateralSheetState();
}

class _QuickAddCollateralSheetState extends State<QuickAddCollateralSheet> {
  String _selectedType = 'REAL_ESTATE';
  bool _isLoading = false;
  bool _isAppraising = false;
  XFile? _pickedDocFile;
  String? _uploadedFileKey;
  CollateralAppraisalResult? _appraisalResult;
  bool _savedSuccessfully = false;
  String? _inlineError;
  String? _inlineSuccess;

  @override
  void dispose() {
    if (!_savedSuccessfully && _uploadedFileKey != null) {
      _cleanupUploadedFile(_uploadedFileKey!);
    }
    super.dispose();
  }

  Future<void> _cleanupUploadedFile(String fileKey) async {
    try {
      if (sl.isRegistered<StorageRepository>()) {
        await sl<StorageRepository>().deleteFile(fileKey);
      }
    } catch (_) {}
  }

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

  Future<void> _handleUploadAndAppraise() async {
    final user = sl.isRegistered<AuthController>()
        ? sl<AuthController>().currentUser
        : null;
    if (user == null ||
        !user.isEkycVerified ||
        user.idCardNumber == null ||
        user.idCardNumber!.trim().length != 12) {
      setState(() {
        _inlineError =
            'Vui lòng xác thực định danh eKYC CCCD ở Hồ sơ cá nhân trước khi đăng ký tài sản bảo đảm.';
        _inlineSuccess = null;
      });
      return;
    }

    final uploadService = sl<ImageUploadService>();
    final picked = await uploadService.pickImageOnly(
      context,
      title: 'Chụp / Chọn Giấy tờ pháp lý tài sản',
      maxWidth: 1600,
      maxHeight: 1600,
      imageQuality: 85,
    );
    if (picked == null || !mounted) return;

    final previousKey = _uploadedFileKey;
    setState(() {
      _isAppraising = true;
      _inlineError = null;
      _inlineSuccess = null;
      _appraisalResult = null;
      _pickedDocFile = picked;
    });

    if (previousKey != null) {
      await _cleanupUploadedFile(previousKey);
      _uploadedFileKey = null;
    }

    String? newUploadedKey;
    try {
      // 1. Tải ảnh chứng từ lên Cloudflare R2 (private bucket)
      final uploadRes = await uploadService.uploadPickedFile(
        picked,
        folder: 'legal-documents',
        filePrefix: 'asset_doc',
        isPublic: false,
      );

      if (!mounted) return;
      newUploadedKey = uploadRes.fileKey;
      if (!uploadRes.isSuccess ||
          newUploadedKey == null ||
          newUploadedKey.isEmpty) {
        throw Exception(
          uploadRes.errorMessage ?? 'Không thể tải giấy tờ lên bộ nhớ lưu trữ.',
        );
      }

      // 2. Gửi ảnh qua Backend để bên thứ 3 (Gemini 3.5 Flash-Lite) thẩm định & kiểm tra trùng lặp
      final appraisal = await widget.loanController.appraiseCollateral(
        assetType: _selectedType,
        legalDocumentUrl: newUploadedKey,
      );

      if (!mounted) {
        await _cleanupUploadedFile(newUploadedKey);
        return;
      }

      if (appraisal == null) {
        throw Exception(
          widget.loanController.errorMessage ??
              'Không thể thẩm định chứng từ tài sản. Vui lòng thử lại.',
        );
      }

      setState(() {
        _uploadedFileKey = newUploadedKey;
        _appraisalResult = appraisal;
        _isAppraising = false;
        _inlineError = null;
        _inlineSuccess =
            'Bên thứ 3 đã thẩm định hợp lệ (${appraisal.appraisalId})! Bấm Lưu để hoàn tất.';
      });
    } catch (e) {
      if (newUploadedKey != null) {
        await _cleanupUploadedFile(newUploadedKey);
      }
      if (!mounted) return;
      setState(() {
        _isAppraising = false;
        _appraisalResult = null;
        _pickedDocFile = null;
        _uploadedFileKey = null;
        _inlineError = e.toString().replaceAll('Exception: ', '');
      });
    }
  }

  Widget _buildInfoRow(String label, String value, {Color? valueColor}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6.0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 118.0,
            child: Text(
              label,
              style: const TextStyle(
                fontSize: 12.0,
                color: AppColors.textSecondary,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: valueColor ?? AppColors.textPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final config = CollateralModel.getConfig(_selectedType);

    return Padding(
      padding: EdgeInsets.only(
        left: 20.0,
        right: 20.0,
        top: 16.0,
        bottom: MediaQuery.of(context).viewInsets.bottom + 20.0,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 40.0,
                height: 4.0,
                decoration: BoxDecoration(
                  color: AppColors.border,
                  borderRadius: BorderRadius.circular(2.0),
                ),
              ),
            ),
            const SizedBox(height: 14.0),

            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8.0),
                  decoration: BoxDecoration(
                    color: AppColors.primarySoft,
                    borderRadius: BorderRadius.circular(10.0),
                  ),
                  child: const Icon(
                    Icons.verified_user_outlined,
                    color: AppColors.primary,
                    size: 20.0,
                  ),
                ),
                const SizedBox(width: 10.0),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Thẩm định & Đăng ký tài sản bảo đảm',
                        style: TextStyle(
                          fontSize: 16.0,
                          fontWeight: FontWeight.bold,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      Text(
                        'Gửi ảnh chứng từ qua đối tác thẩm định độc lập',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16.0),

            // 1. Chọn loại tài sản
            const Text(
              'Loại tài sản',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: AppColors.textPrimary,
              ),
            ),
            const SizedBox(height: 6.0),
            DropdownButtonFormField<String>(
              initialValue: _selectedType,
              decoration: InputDecoration(
                filled: true,
                fillColor: AppColors.surface,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 14.0,
                  vertical: 12.0,
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12.0),
                  borderSide: const BorderSide(color: AppColors.border),
                ),
              ),
              items: CollateralModel.typeConfigs.entries.map((e) {
                return DropdownMenuItem(
                  value: e.key,
                  child: Text(e.value.displayName),
                );
              }).toList(),
              onChanged: (_isAppraising || _isLoading)
                  ? null
                  : (val) async {
                      if (val != null && val != _selectedType) {
                        final oldKey = _uploadedFileKey;
                        setState(() {
                          _selectedType = val;
                          _appraisalResult = null;
                          _pickedDocFile = null;
                          _uploadedFileKey = null;
                          _inlineError = null;
                          _inlineSuccess = null;
                        });
                        if (oldKey != null) {
                          await _cleanupUploadedFile(oldKey);
                        }
                      }
                    },
            ),
            const SizedBox(height: 6.0),
            Text(
              'Hạn mức ${config.displayName}: ${config.limitRangeText}',
              style: const TextStyle(
                fontSize: 11.0,
                color: AppColors.textSecondary,
              ),
            ),
            const SizedBox(height: 14.0),

            // 2. Chụp / Tải giấy tờ pháp lý gửi bên thứ 3 thẩm định
            InkWell(
              onTap: (_isAppraising || _isLoading)
                  ? null
                  : _handleUploadAndAppraise,
              borderRadius: BorderRadius.circular(12.0),
              child: Container(
                padding: const EdgeInsets.all(14.0),
                decoration: BoxDecoration(
                  color: _appraisalResult != null
                      ? AppColors.success.withValues(alpha: 0.08)
                      : AppColors.primarySoft,
                  borderRadius: BorderRadius.circular(12.0),
                  border: Border.all(
                    color: _appraisalResult != null
                        ? AppColors.success
                        : AppColors.primary.withValues(alpha: 0.35),
                  ),
                ),
                child: Row(
                  children: [
                    if (_isAppraising)
                      const SizedBox(
                        width: 24.0,
                        height: 24.0,
                        child: CircularProgressIndicator(strokeWidth: 2.2),
                      )
                    else
                      Icon(
                        _appraisalResult != null
                            ? Icons.verified_rounded
                            : Icons.document_scanner_outlined,
                        color: _appraisalResult != null
                            ? AppColors.success
                            : AppColors.primary,
                        size: 24.0,
                      ),
                    const SizedBox(width: 12.0),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _isAppraising
                                ? 'Đang gửi ảnh sang bên thứ 3 thẩm định...'
                                : (_appraisalResult != null
                                      ? 'Đã thẩm định chứng từ hợp lệ'
                                      : 'Chụp / Tải giấy tờ để thẩm định (Bắt buộc)'),
                            style: TextStyle(
                              fontSize: 13.0,
                              fontWeight: FontWeight.w700,
                              color: _appraisalResult != null
                                  ? AppColors.success
                                  : AppColors.primary,
                            ),
                          ),
                          const SizedBox(height: 2.0),
                          Text(
                            _isAppraising
                                ? 'Đang kiểm tra thật/giả, chính chủ eKYC, thời hạn & chống trùng lặp'
                                : (_appraisalResult != null
                                      ? 'Chạm để gửi ảnh chứng từ khác'
                                      : 'Sổ hồng / Cavet xe / Sổ tiết kiệm / Chứng thư thẩm định'),
                            style: const TextStyle(
                              fontSize: 11.0,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),

            // 3. Kết quả thẩm định từ bên thứ 3 (chỉ đọc)
            if (_appraisalResult != null) ...[
              const SizedBox(height: 14.0),
              Container(
                padding: const EdgeInsets.all(14.0),
                decoration: BoxDecoration(
                  color: AppColors.background,
                  borderRadius: BorderRadius.circular(12.0),
                  border: Border.all(color: AppColors.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Row(
                      children: [
                        Icon(
                          Icons.lock_outline_rounded,
                          size: 15.0,
                          color: AppColors.primary,
                        ),
                        SizedBox(width: 6.0),
                        Text(
                          'KẾT QUẢ THẨM ĐỊNH BÊN THỨ 3',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: AppColors.primary,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10.0),
                    _buildInfoRow('Tên tài sản:', _appraisalResult!.assetName),
                    _buildInfoRow(
                      'Giá trị thẩm định:',
                      _formatCurrency(_appraisalResult!.appraisedValue),
                      valueColor: AppColors.primary,
                    ),
                    if (_appraisalResult!.ownerIdCard != null)
                      _buildInfoRow(
                        'CCCD chính chủ:',
                        _appraisalResult!.ownerIdCard!,
                      ),
                    if (_appraisalResult!.certificateNumber != null)
                      _buildInfoRow(
                        'Mã chứng từ / BKS:',
                        _appraisalResult!.certificateNumber!,
                      ),
                    if (_appraisalResult!.issuerName != null)
                      _buildInfoRow(
                        'Đơn vị phát hành:',
                        _appraisalResult!.issuerName!,
                      ),
                    _buildInfoRow(
                      'Đơn vị thẩm định:',
                      'Gemini 3.5 Flash-Lite (${_appraisalResult!.appraisalId})',
                      valueColor: AppColors.success,
                    ),
                    _buildInfoRow(
                      'Kết luận:',
                      _appraisalResult!.appraisalSummary,
                    ),
                  ],
                ),
              ),
            ],

            if (_inlineError != null) ...[
              const SizedBox(height: 12.0),
              Container(
                padding: const EdgeInsets.all(10.0),
                decoration: BoxDecoration(
                  color: AppColors.error.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(10.0),
                  border: Border.all(
                    color: AppColors.error.withValues(alpha: 0.35),
                  ),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(
                      Icons.error_outline_rounded,
                      color: AppColors.error,
                      size: 17.0,
                    ),
                    const SizedBox(width: 8.0),
                    Expanded(
                      child: Text(
                        _inlineError!,
                        style: const TextStyle(
                          fontSize: 12.0,
                          color: AppColors.error,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ] else if (_inlineSuccess != null) ...[
              const SizedBox(height: 12.0),
              Container(
                padding: const EdgeInsets.all(10.0),
                decoration: BoxDecoration(
                  color: AppColors.success.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(10.0),
                  border: Border.all(
                    color: AppColors.success.withValues(alpha: 0.35),
                  ),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.check_circle_outline_rounded,
                      color: AppColors.success,
                      size: 17.0,
                    ),
                    const SizedBox(width: 8.0),
                    Expanded(
                      child: Text(
                        _inlineSuccess!,
                        style: const TextStyle(
                          fontSize: 12.0,
                          color: AppColors.success,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 18.0),

            // 4. Nút Lưu
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 13.0),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12.0),
                  ),
                  elevation: 0,
                ),
                onPressed: (_isLoading || _isAppraising)
                    ? null
                    : () async {
                        if (_pickedDocFile == null ||
                            _appraisalResult == null) {
                          setState(() {
                            _inlineSuccess = null;
                            _inlineError =
                                'Vui lòng tải lên ảnh chứng từ và hoàn tất thẩm định bên thứ 3 trước khi lưu.';
                          });
                          return;
                        }

                        setState(() {
                          _isLoading = true;
                          _inlineError = null;
                        });

                        final success = await widget.loanController
                            .addCollateral(
                              name: _appraisalResult!.assetName,
                              type: _appraisalResult!.assetType,
                              value: _appraisalResult!.appraisedValue,
                              appraisalId: _appraisalResult!.appraisalId,
                              loanId: widget.loanId,
                              description: _appraisalResult!.appraisalSummary,
                              legalDocumentUrl:
                                  _appraisalResult!.legalDocumentUrl,
                              certificateNumber:
                                  _appraisalResult!.certificateNumber,
                              valuationDate: _appraisalResult!.valuationDate,
                            );

                        if (!context.mounted) return;
                        setState(() => _isLoading = false);

                        if (success &&
                            widget.loanController.collaterals.isNotEmpty) {
                          _savedSuccessfully = true;
                          final created =
                              widget.loanController.collaterals.first;
                          Navigator.pop(context);
                          widget.onCollateralAdded(created);
                          AppSnackBar.showSuccess(
                            context,
                            'Đã lưu tài sản "${created.name}" (${_formatCurrency(created.value)})!',
                          );
                        } else {
                          setState(() {
                            _inlineError =
                                widget.loanController.errorMessage ??
                                'Không thể lưu tài sản bảo đảm. Vui lòng thử lại.';
                          });
                        }
                      },
                child: _isLoading
                    ? const SizedBox(
                        width: 20.0,
                        height: 20.0,
                        child: CircularProgressIndicator(
                          color: Colors.white,
                          strokeWidth: 2.0,
                        ),
                      )
                    : const Text(
                        'Lưu tài sản bảo đảm',
                        style: TextStyle(
                          fontSize: 15.0,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
