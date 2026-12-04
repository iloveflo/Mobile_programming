import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../layout/responsive_layout.dart';
import '../models/storage_upload_model.dart';
import '../repositories/interfaces/storage_repository.dart';
import '../widgets/common/app_colors.dart';

typedef ImageCompressor = Future<Uint8List> Function(Uint8List bytes);

/// Dịch vụ tiện ích chọn ảnh từ thiết bị, nén và tải lên Cloudflare R2
class ImageUploadService {
  final StorageRepository storageRepository;
  final ImagePicker picker;
  final ImageCompressor _compressor;

  ImageUploadService({
    required this.storageRepository,
    ImagePicker? picker,
    ImageCompressor? compressor,
  }) : picker = picker ?? ImagePicker(),
       _compressor = compressor ?? _defaultJpegCompressor;

  static const MethodChannel _imageChannel = MethodChannel(
    'fincredit/image_utils',
  );

  static Future<Uint8List> _defaultJpegCompressor(Uint8List bytes) async {
    if (!Platform.isAndroid) return bytes;
    final compressed = await _imageChannel.invokeMethod<Uint8List>(
      'compressToJpeg',
      {'bytes': bytes, 'maxWidth': 1600, 'maxHeight': 1600, 'quality': 82},
    );
    return compressed ?? bytes;
  }

  /// Chuẩn hóa và nén ảnh sang JPEG tối ưu dung lượng trước khi upload R2.
  /// Nếu nền tảng không hỗ trợ nén (ví dụ môi trường test), tự động fallback về ảnh gốc.
  Future<({Uint8List bytes, String extension, String contentType})>
  _prepareImagePayload(XFile pickedFile) async {
    final originalBytes = await pickedFile.readAsBytes();
    final rawExt = pickedFile.name.contains('.')
        ? pickedFile.name.split('.').last.toLowerCase()
        : 'jpg';
    final originalContentType = rawExt == 'png'
        ? 'image/png'
        : rawExt == 'webp'
        ? 'image/webp'
        : 'image/jpeg';

    if (originalBytes.isEmpty) {
      return (
        bytes: originalBytes,
        extension: rawExt,
        contentType: originalContentType,
      );
    }

    try {
      final compressed = await _compressor(originalBytes);
      final shouldUseCompressed =
          compressed.isNotEmpty &&
          (rawExt != 'jpg' && rawExt != 'jpeg' ||
              compressed.length < originalBytes.length);
      if (shouldUseCompressed) {
        return (bytes: compressed, extension: 'jpg', contentType: 'image/jpeg');
      }
    } catch (_) {
      // Fallback an toàn về dữ liệu gốc nếu plugin nén chưa sẵn sàng
    }

    return (
      bytes: originalBytes,
      extension: rawExt,
      contentType: originalContentType,
    );
  }

  Future<UploadResultModel> _uploadPreparedXFile(
    XFile pickedFile, {
    required String folder,
    required String filePrefix,
    bool isPublic = false,
    Map<String, dynamic>? metadata,
  }) async {
    final prepared = await _prepareImagePayload(pickedFile);
    final timestamp = DateTime.now().millisecondsSinceEpoch;
    final fileName = '${filePrefix}_$timestamp.${prepared.extension}';

    return await storageRepository.uploadImageFile(
      bytes: prepared.bytes,
      folder: folder,
      fileName: fileName,
      contentType: prepared.contentType,
      isPublic: isPublic,
      metadata: metadata,
    );
  }

  /// Hiển thị Bottom Sheet cho người dùng chọn giữa Chụp ảnh (Camera) hoặc Thư viện (Gallery)
  Future<ImageSource?> showSourceSelector(
    BuildContext context, {
    String title = 'Chọn nguồn hình ảnh',
    String subtitle = 'Tải ảnh chất lượng cao lên máy chủ bảo mật FinCredit',
  }) async {
    return showModalBottomSheet<ImageSource>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20.0)),
      ),
      builder: (ctx) => ResponsiveBottomSheetBody(
        padding: const EdgeInsets.symmetric(horizontal: 20.0, vertical: 18.0),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 38.0,
                height: 4.0,
                decoration: BoxDecoration(
                  color: Colors.grey.shade300,
                  borderRadius: BorderRadius.circular(2.0),
                ),
              ),
            ),
            const SizedBox(height: 14.0),
            Text(
              title,
              style: const TextStyle(
                fontSize: 16.5,
                fontWeight: FontWeight.bold,
                color: AppColors.textPrimary,
              ),
            ),
            const SizedBox(height: 4.0),
            Text(
              subtitle,
              style: const TextStyle(
                fontSize: 12.0,
                color: AppColors.textSecondary,
              ),
            ),
            const SizedBox(height: 16.0),
            ListTile(
              leading: Container(
                padding: const EdgeInsets.all(10.0),
                decoration: BoxDecoration(
                  color: AppColors.primary.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(10.0),
                ),
                child: const Icon(
                  Icons.camera_alt_rounded,
                  color: AppColors.primary,
                  size: 22.0,
                ),
              ),
              title: const Text(
                'Chụp ảnh trực tiếp bằng Camera',
                style: TextStyle(
                  fontSize: 14.0,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textPrimary,
                ),
              ),
              subtitle: const Text(
                'Sử dụng camera thiết bị để chụp hợp đồng hoặc tài liệu',
                style: TextStyle(
                  fontSize: 11.5,
                  color: AppColors.textSecondary,
                ),
              ),
              onTap: () => Navigator.pop(ctx, ImageSource.camera),
            ),
            const Divider(height: 12.0),
            ListTile(
              leading: Container(
                padding: const EdgeInsets.all(10.0),
                decoration: BoxDecoration(
                  color: const Color(0xFF0891B2).withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(10.0),
                ),
                child: const Icon(
                  Icons.photo_library_rounded,
                  color: Color(0xFF0891B2),
                  size: 22.0,
                ),
              ),
              title: const Text(
                'Chọn ảnh từ Thư viện (Gallery)',
                style: TextStyle(
                  fontSize: 14.0,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textPrimary,
                ),
              ),
              subtitle: const Text(
                'Tải tệp ảnh có sẵn từ bộ nhớ thiết bị',
                style: TextStyle(
                  fontSize: 11.5,
                  color: AppColors.textSecondary,
                ),
              ),
              onTap: () => Navigator.pop(ctx, ImageSource.gallery),
            ),
            const SizedBox(height: 10.0),
          ],
        ),
      ),
    );
  }

  /// Chọn ảnh từ Camera/Thư viện (chỉ trả về XFile để xử lý/quét trước khi upload)
  Future<XFile?> pickImageOnly(
    BuildContext context, {
    String title = 'Chọn nguồn hình ảnh',
    double maxWidth = 2048,
    double maxHeight = 2048,
    int imageQuality = 92,
  }) async {
    final source = await showSourceSelector(context, title: title);
    if (source == null) return null;
    try {
      return await picker.pickImage(
        source: source,
        maxWidth: maxWidth,
        maxHeight: maxHeight,
        imageQuality: imageQuality,
      );
    } catch (e) {
      if (context.mounted) {
        final msg = e.toString().contains('denied')
            ? 'Ứng dụng chưa được cấp quyền truy cập Camera hoặc Thư viện ảnh.'
            : 'Không thể mở Camera/Thư viện ảnh: ${e.toString().replaceAll('Exception: ', '')}';
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(msg), backgroundColor: AppColors.error),
        );
      }
      return null;
    }
  }

  /// Tải dữ liệu XFile lên Cloudflare R2 sau khi đã kiểm tra/quét hợp lệ
  Future<UploadResultModel> uploadPickedFile(
    XFile pickedFile, {
    required String folder,
    required String filePrefix,
    bool isPublic = false,
    Map<String, dynamic>? metadata,
  }) async {
    try {
      return await _uploadPreparedXFile(
        pickedFile,
        folder: folder,
        filePrefix: filePrefix,
        isPublic: isPublic,
        metadata: metadata,
      );
    } catch (e) {
      return UploadResultModel.failure(
        'Lỗi xử lý hình ảnh: ${e.toString().replaceAll('Exception: ', '')}',
      );
    }
  }

  /// Quy trình chọn và tải ảnh hoàn chỉnh:
  /// 1. Mở bộ chọn (Camera / Thư viện)
  /// 2. Tự động nén chất lượng & kích thước tối ưu
  /// 3. Xin Presigned URL từ Backend
  /// 4. Đẩy nhị phân lên Cloudflare R2
  /// 5. Báo Backend lưu vào CSDL
  Future<UploadResultModel?> pickAndUploadImage(
    BuildContext context, {
    required String folder,
    required String filePrefix,
    bool isPublic = false,
    String title = 'Chọn nguồn hình ảnh',
    Map<String, dynamic>? metadata,
  }) async {
    final source = await showSourceSelector(context, title: title);
    if (source == null) return null;

    try {
      // 1. Chọn và nén tự động (giới hạn 1600px, chất lượng 85% để tối ưu dung lượng)
      final XFile? pickedFile = await picker.pickImage(
        source: source,
        maxWidth: 1600,
        maxHeight: 1600,
        imageQuality: 85,
      );

      if (pickedFile == null) return null;

      // 2. Nén chuẩn hóa sang JPEG & tải lên qua StorageRepository
      return await _uploadPreparedXFile(
        pickedFile,
        folder: folder,
        filePrefix: filePrefix,
        isPublic: isPublic,
        metadata: metadata,
      );
    } catch (e) {
      return UploadResultModel.failure(
        'Lỗi xử lý hình ảnh: ${e.toString().replaceAll('Exception: ', '')}',
      );
    }
  }
}
