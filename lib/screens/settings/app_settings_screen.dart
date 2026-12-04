import 'package:flutter/material.dart';

import '../../controllers/auth_controller.dart';
import '../../controllers/payment_schedule_controller.dart';
import '../../models/notification_preference_model.dart';
import '../../models/session_model.dart';
import '../../routes/app_router.dart';
import '../../service_locator.dart';
import '../../services/biometric_auth_service.dart';
import '../../services/session_storage_service.dart';
import '../../services/cache_service.dart';
import '../../widgets/widget.dart';

/// Màn hình Cài đặt Hệ thống & Bảo mật Ứng dụng (AppSettingsScreen)
/// Tích hợp đầy đủ cấu hình thông báo, bảo mật sinh trắc học, quản lý phiên thiết bị và hệ thống.
class AppSettingsScreen extends StatefulWidget {
  const AppSettingsScreen({super.key});

  @override
  State<AppSettingsScreen> createState() => _AppSettingsScreenState();
}

class _AppSettingsScreenState extends State<AppSettingsScreen> {
  final AuthController _authController = sl<AuthController>();
  final PaymentScheduleController _scheduleController =
      sl<PaymentScheduleController>();
  final CacheService _cacheService = sl<CacheService>();

  bool _isClearingCache = false;
  String _cacheSize = 'Đang tính toán...';

  @override
  void initState() {
    super.initState();
    // Luôn tải danh sách phiên thiết bị đăng nhập thực tế của tài khoản
    _authController.loadSessions();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scheduleController.loadNotificationPreference(
        userId: _authController.currentUser?.userId,
      );
      _loadCacheSize();
    });
  }

  Future<void> _loadCacheSize() async {
    final size = await _cacheService.getFormattedCacheSize();
    if (mounted) {
      setState(() {
        _cacheSize = size;
      });
    }
  }

  Future<void> _clearCache() async {
    setState(() {
      _isClearingCache = true;
    });
    final success = await _cacheService.clearCache();
    await _loadCacheSize();
    if (!mounted) return;
    setState(() {
      _isClearingCache = false;
    });
    if (success) {
      AppSnackBar.showSuccess(
        context,
        'Đã dọn dẹp bộ nhớ đệm (cache) thiết bị thành công!',
      );
    } else {
      AppSnackBar.showError(
        context,
        'Không thể dọn dẹp một số tệp bộ nhớ đệm đang hoạt động.',
      );
    }
  }

  Future<void> _toggleNotificationSetting({
    bool? balanceNotice,
    bool? monthlyStatementEmail,
  }) async {
    final currentPref =
        _scheduleController.preference ??
        const NotificationPreferenceModel(
          id: 1,
          userId: 1,
          pushEnabled: true,
          emailEnabled: true,
          reminderDays: 3,
          balanceFluctuationEnabled: true,
          monthlyStatementEnabled: true,
        );

    final updated = currentPref.copyWith(
      balanceFluctuationEnabled: balanceNotice,
      monthlyStatementEnabled: monthlyStatementEmail,
    );

    final success = await _scheduleController.updatePreference(
      updated,
      userEmail: _authController.currentUser?.email,
      userPhone: _authController.currentUser?.phone,
    );

    if (!mounted) return;
    if (success) {
      AppSnackBar.showSuccess(
        context,
        'Đã cập nhật thiết lập thông báo thành công!',
      );
    } else if (_scheduleController.errorMessage != null) {
      AppSnackBar.showError(context, _scheduleController.errorMessage!);
    }
  }

  Future<void> _handleToggleBiometric(bool val) async {
    if (val) {
      if (sl.isRegistered<SessionStorageService>()) {
        final existing = await sl<SessionStorageService>()
            .getBiometricBinding();
        final currentEmail = _authController.currentUser?.email
            .trim()
            .toLowerCase();
        if (!mounted) return;
        if (existing != null &&
            currentEmail != null &&
            existing.identifier.toLowerCase() != currentEmail) {
          final confirmed = await showDialog<bool>(
            context: context,
            builder: (ctx) => AlertDialog(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16.0),
              ),
              title: const Text(
                'Thay thế liên kết vân tay?',
                style: TextStyle(fontSize: 17.0, fontWeight: FontWeight.bold),
              ),
              content: Text(
                'Thiết bị này đang liên kết vân tay với tài khoản ${existing.fullName ?? existing.identifier}.\n\nNếu tiếp tục, liên kết vân tay cũ sẽ bị thay thế bằng tài khoản hiện tại (${_authController.currentUser?.email}).',
                style: const TextStyle(
                  fontSize: 13.5,
                  color: AppColors.textSecondary,
                  height: 1.4,
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  child: const Text('Hủy'),
                ),
                ElevatedButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  child: const Text('Thay thế liên kết'),
                ),
              ],
            ),
          );
          if (confirmed != true || !mounted) return;
        }
      }

      final bioResult = await sl<BiometricAuthService>()
          .authenticateFingerprint(
            reason:
                'Quét vân tay để bật đăng nhập nhanh trên thiết bị Android này',
          );
      if (!mounted) return;
      if (!bioResult.isSuccess) {
        AppSnackBar.showError(
          context,
          bioResult.errorMessage ??
              'Không thể kích hoạt vân tay. Vui lòng kiểm tra cảm biến vân tay của thiết bị.',
        );
        return;
      }
    }

    final success = await _authController.setBiometricEnabled(val);
    if (!mounted) return;
    if (success) {
      AppSnackBar.showSuccess(
        context,
        val
            ? 'Đã bật xác thực vân tay thành công!'
            : 'Đã tắt xác thực vân tay.',
      );
    } else if (_authController.errorMessage != null) {
      AppSnackBar.showError(context, _authController.errorMessage!);
    }
  }

  Future<void> _handleToggleAutoLock(bool val) async {
    final success = await _authController.setAutoLockEnabled(val);
    if (!mounted) return;
    if (success) {
      AppSnackBar.showSuccess(
        context,
        val
            ? 'Đã kích hoạt tự động khóa sau 5 phút!'
            : 'Đã tắt tự động khóa ứng dụng.',
      );
    } else if (_authController.errorMessage != null) {
      AppSnackBar.showError(context, _authController.errorMessage!);
    }
  }

  String _getReminderSubtitle() {
    final pref = _scheduleController.preference;
    if (pref == null) return 'Nhắc trước 3 ngày • Kênh: Push, Email';
    final channels = <String>[];
    if (pref.pushEnabled) channels.add('Push');
    if (pref.emailEnabled) channels.add('Email');
    final channelStr = channels.isEmpty
        ? 'Tất cả kênh tắt'
        : channels.join(', ');
    return 'Nhắc trước ${pref.reminderDays} ngày • Kênh: $channelStr';
  }

  void _openNotificationPreferences() {
    final pref =
        _scheduleController.preference ??
        const NotificationPreferenceModel(
          id: 1,
          userId: 1,
          pushEnabled: true,
          emailEnabled: true,
          reminderDays: 3,
        );

    NotificationPreferenceSheet.show(
      context,
      currentPreference: pref,
      userEmail: _authController.currentUser?.email,
      userPhone: _authController.currentUser?.phone,
      onSave: (newPref) async {
        final success = await _scheduleController.updatePreference(
          newPref,
          userEmail: _authController.currentUser?.email,
          userPhone: _authController.currentUser?.phone,
        );
        if (success && mounted) {
          AppSnackBar.showSuccess(
            context,
            'Đã cập nhật cấu hình nhắc nợ thành công!',
          );
        } else if (_scheduleController.errorMessage != null && mounted) {
          AppSnackBar.showError(context, _scheduleController.errorMessage!);
        }
        return success;
      },
    );
  }

  void _confirmRevokeSession(SessionModel session) {
    showDialog(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16.0),
        ),
        title: const Text(
          'Thu hồi phiên đăng nhập?',
          style: TextStyle(fontSize: 18.0, fontWeight: FontWeight.bold),
        ),
        content: Text(
          'Thiết bị "${_cleanDeviceName(session.deviceName)}" (${session.platform}) sẽ bị đăng xuất khỏi tài khoản ngay lập tức.',
          style: const TextStyle(
            fontSize: 14.0,
            color: AppColors.textSecondary,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogCtx),
            child: const Text('Hủy'),
          ),
          ElevatedButton(
            onPressed: () async {
              Navigator.pop(dialogCtx);
              await _authController.revokeSession(session.id);
              if (!mounted) {
                return;
              }
              AppSnackBar.showSuccess(
                context,
                'Đã thu hồi phiên trên ${_cleanDeviceName(session.deviceName)}',
              );
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.error,
              foregroundColor: Colors.white,
              elevation: 0,
            ),
            child: const Text('Thu hồi'),
          ),
        ],
      ),
    );
  }

  void _confirmLogout() {
    showDialog(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16.0),
        ),
        title: const Row(
          children: [
            Icon(Icons.logout_rounded, color: AppColors.error),
            SizedBox(width: 8.0),
            Text(
              'Đăng xuất tài khoản',
              style: TextStyle(fontSize: 18.0, fontWeight: FontWeight.bold),
            ),
          ],
        ),
        content: const Text(
          'Bạn có chắc chắn muốn kết thúc phiên đăng nhập?',
          style: TextStyle(fontSize: 14.0, color: AppColors.textSecondary),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogCtx),
            child: const Text('Không'),
          ),
          ElevatedButton(
            onPressed: () async {
              Navigator.pop(dialogCtx);
              await _authController.logout();
              if (!mounted) {
                return;
              }
              Navigator.pushNamedAndRemoveUntil(
                context,
                AppRouter.login,
                (route) => false,
              );
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.error,
              foregroundColor: Colors.white,
              elevation: 0,
            ),
            child: const Text('Đăng xuất'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.surface,
        elevation: 0,
        automaticallyImplyLeading: false,
        leading: Navigator.canPop(context)
            ? IconButton(
                icon: const Icon(
                  Icons.arrow_back_ios_new_rounded,
                  color: AppColors.textPrimary,
                ),
                onPressed: () => Navigator.pop(context),
              )
            : null,
        title: const Text(
          'Cài đặt & Bảo mật',
          style: TextStyle(
            fontSize: 18.0,
            fontWeight: FontWeight.w700,
            color: AppColors.textPrimary,
          ),
        ),
      ),
      body: ListenableBuilder(
        listenable: Listenable.merge([_authController, _scheduleController]),
        builder: (context, _) {
          final sessions = _authController.activeSessions;
          if (_authController.currentUser == null ||
              (_scheduleController.errorMessage != null &&
                  _scheduleController.preference == null &&
                  sessions.isEmpty)) {
            return ConnectionErrorView(
              message:
                  _scheduleController.errorMessage ??
                  _authController.errorMessage,
              onRetry: () {
                _authController.loadSessions();
                _scheduleController.loadNotificationPreference(
                  userId: _authController.currentUser?.userId,
                );
              },
            );
          }

          // Tính toán điểm sức khỏe bảo mật tài khoản dựa trên sinh trắc học
          final int score = _authController.biometricEnabled ? 95 : 75;
          final String ratingText = score >= 90
              ? 'RẤT TỐT'
              : (score >= 70 ? 'KHÁ' : 'TRUNG BÌNH');
          final Color ratingColor = score >= 90
              ? AppColors.success
              : (score >= 70 ? const Color(0xFFF59E0B) : AppColors.error);
          final double progressValue = score / 100.0;

          return ListView(
            padding: const EdgeInsets.symmetric(
              horizontal: 16.0,
              vertical: 14.0,
            ),
            children: [
              // 1. Thẻ Sức khỏe Bảo mật Tài khoản
              Container(
                padding: const EdgeInsets.all(18.0),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [AppColors.primary, Color(0xFF1565C0)],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(16.0),
                  boxShadow: [
                    BoxShadow(
                      color: AppColors.primary.withValues(alpha: 0.25),
                      blurRadius: 12.0,
                      offset: const Offset(0, 4),
                    ),
                  ],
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
                                Icons.security_rounded,
                                color: Colors.white,
                                size: 22.0,
                              ),
                              SizedBox(width: 8.0),
                              Expanded(
                                child: Text(
                                  'Sức khỏe bảo mật tài khoản',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 14.5,
                                    fontWeight: FontWeight.w600,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8.0),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10.0,
                            vertical: 4.0,
                          ),
                          decoration: BoxDecoration(
                            color: ratingColor,
                            borderRadius: BorderRadius.circular(12.0),
                          ),
                          child: Text(
                            ratingText,
                            style: const TextStyle(
                              fontSize: 11.0,
                              fontWeight: FontWeight.w700,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16.0),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Expanded(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Text(
                                  '$score',
                                  style: const TextStyle(
                                    fontSize: 36.0,
                                    fontWeight: FontWeight.w800,
                                    color: Colors.white,
                                  ),
                                ),
                                const Text(
                                  ' / 100 Điểm',
                                  style: TextStyle(
                                    fontSize: 16.0,
                                    color: Color(0xFFBFDBFE),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 8.0),
                        const Flexible(
                          child: SecurityBadge(
                            title: 'CHUẨN CIC',
                            protocol: 'TLS 1.3',
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12.0),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(4.0),
                      child: LinearProgressIndicator(
                        value: progressValue,
                        minHeight: 6.0,
                        backgroundColor: const Color(0xFF1E3A8A),
                        valueColor: AlwaysStoppedAnimation<Color>(ratingColor),
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 20.0),

              // 2. Nhóm: Phương thức xác thực & Bảo mật tài khoản
              _buildSectionHeader('Phương thức xác thực'),
              ListenableBuilder(
                listenable: _authController,
                builder: (context, child) {
                  return _buildCard([
                    SwitchListTile(
                      value: _authController.isBiometricEnabled,
                      activeThumbColor: AppColors.primary,
                      activeTrackColor: AppColors.primarySoft,
                      title: const Text(
                        'Sinh trắc học (Vân tay)',
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      subtitle: const Text(
                        'Đăng nhập nhanh an toàn trên thiết bị này',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: AppColors.textSecondary,
                        ),
                      ),
                      onChanged: _handleToggleBiometric,
                    ),
                    const Divider(height: 1.0),
                    SwitchListTile(
                      value: _authController.isAutoLockEnabled,
                      activeThumbColor: AppColors.primary,
                      activeTrackColor: AppColors.primarySoft,
                      title: const Text(
                        'Tự động khóa sau 5 phút',
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      subtitle: const Text(
                        'Yêu cầu xác thực khi mở lại app ở chế độ nền',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: AppColors.textSecondary,
                        ),
                      ),
                      onChanged: _handleToggleAutoLock,
                    ),
                  ]);
                },
              ),

              const SizedBox(height: 20.0),

              // 3. Nhóm: Quản lý Phiên đăng nhập thiết bị
              Row(
                children: [
                  Expanded(
                    child: _buildSectionHeader('Phiên đăng nhập thiết bị'),
                  ),
                  const SizedBox(width: 8.0),
                  Padding(
                    padding: const EdgeInsets.only(right: 4.0, bottom: 8.0),
                    child: Text(
                      '${sessions.length} thiết bị',
                      style: const TextStyle(
                        fontSize: 12.0,
                        color: AppColors.primary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
              _buildCard([
                for (int i = 0; i < sessions.length; i++) ...[
                  if (i > 0)
                    const Divider(
                      height: 1.0,
                      indent: 64.0,
                      color: AppColors.border,
                    ),
                  _buildSessionTile(sessions[i]),
                ],
              ]),

              const SizedBox(height: 20.0),

              // 4. Nhóm: Thông báo & Nhắc nợ
              _buildSectionHeader('Thông báo & Nhắc nợ'),
              ListenableBuilder(
                listenable: _scheduleController,
                builder: (context, _) {
                  final pref = _scheduleController.preference;
                  final isBalanceNotice =
                      pref?.balanceFluctuationEnabled ?? true;
                  final isStatementEmail =
                      pref?.monthlyStatementEnabled ?? true;

                  return _buildCard([
                    ListTile(
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 16.0,
                        vertical: 4.0,
                      ),
                      leading: Container(
                        padding: const EdgeInsets.all(8.0),
                        decoration: BoxDecoration(
                          color: AppColors.primarySoft,
                          borderRadius: BorderRadius.circular(10.0),
                        ),
                        child: const Icon(
                          Icons.alarm_on_rounded,
                          color: AppColors.primary,
                          size: 22.0,
                        ),
                      ),
                      title: const Text(
                        'Cấu hình nhắc nợ định kỳ',
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      subtitle: Text(
                        _getReminderSubtitle(),
                        style: const TextStyle(
                          fontSize: 11.5,
                          color: AppColors.textSecondary,
                        ),
                      ),
                      trailing: const Icon(
                        Icons.arrow_forward_ios_rounded,
                        size: 14.0,
                        color: AppColors.textSecondary,
                      ),
                      onTap: _openNotificationPreferences,
                    ),
                    const Divider(height: 1.0),
                    SwitchListTile(
                      value: isBalanceNotice,
                      activeThumbColor: AppColors.primary,
                      activeTrackColor: AppColors.primarySoft,
                      title: const Text(
                        'Thông báo biến động dư nợ',
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      subtitle: const Text(
                        'Cập nhật sau mỗi lần thanh toán hoặc giải ngân',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: AppColors.textSecondary,
                        ),
                      ),
                      onChanged: (val) =>
                          _toggleNotificationSetting(balanceNotice: val),
                    ),
                    const Divider(height: 1.0),
                    SwitchListTile(
                      value: isStatementEmail,
                      activeThumbColor: AppColors.primary,
                      activeTrackColor: AppColors.primarySoft,
                      title: const Text(
                        'Gửi sao kê qua Email định kỳ',
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      subtitle: const Text(
                        'Báo cáo tổng hợp số dư và lãi suất ngày 01 hàng tháng',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: AppColors.textSecondary,
                        ),
                      ),
                      onChanged: (val) => _toggleNotificationSetting(
                        monthlyStatementEmail: val,
                      ),
                    ),
                  ]);
                },
              ),

              const SizedBox(height: 20.0),

              // 5. Nhóm: Dữ liệu & Bộ nhớ tạm
              _buildSectionHeader('Dữ liệu & Bộ nhớ tạm'),
              _buildCard([
                ListTile(
                  title: const Text(
                    'Dung lượng bộ nhớ đệm',
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  subtitle: Text(
                    'Đang chiếm dụng: $_cacheSize',
                    style: const TextStyle(
                      fontSize: 11.5,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  trailing: OutlinedButton(
                    onPressed: _isClearingCache ? null : _clearCache,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.error,
                      side: const BorderSide(color: Color(0xFFFECACA)),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8.0),
                      ),
                    ),
                    child: _isClearingCache
                        ? const SizedBox(
                            width: 14.0,
                            height: 14.0,
                            child: CircularProgressIndicator(
                              strokeWidth: 2.0,
                              valueColor: AlwaysStoppedAnimation<Color>(
                                AppColors.error,
                              ),
                            ),
                          )
                        : const Text(
                            'Xóa cache',
                            style: TextStyle(fontSize: 12.0),
                          ),
                  ),
                ),
              ]),

              const SizedBox(height: 20.0),

              // 6. Nhóm: Thông tin ứng dụng
              _buildSectionHeader('Thông tin ứng dụng'),
              _buildCard([
                const ListTile(
                  title: Text(
                    'Phiên bản ứng dụng',
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  trailing: Text(
                    '1.0.0+1 (Release)',
                    style: TextStyle(
                      fontSize: 13.0,
                      fontWeight: FontWeight.w500,
                      color: AppColors.primary,
                    ),
                  ),
                ),
                const Divider(height: 1.0),
                const ListTile(
                  title: Text(
                    'Tiêu chuẩn an ninh',
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  trailing: Text(
                    'TLS 1.3 • Chuẩn CIC SBV',
                    style: TextStyle(
                      fontSize: 12.0,
                      color: AppColors.success,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const Divider(height: 1.0),
                ListTile(
                  title: const Text(
                    'Điều khoản sử dụng & Chính sách bảo mật',
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  trailing: const Icon(
                    Icons.open_in_new_rounded,
                    size: 18.0,
                    color: AppColors.textSecondary,
                  ),
                  onTap: () {
                    AppSnackBar.showInfo(
                      context,
                      'Mở chính sách bảo mật dữ liệu FinCredit (Bảo mật theo quy định NHNN).',
                    );
                  },
                ),
              ]),

              const SizedBox(height: 24.0),

              // 7. Nút Đăng xuất tài khoản
              OutlinedButton.icon(
                onPressed: _confirmLogout,
                icon: const Icon(
                  Icons.logout_rounded,
                  color: AppColors.error,
                  size: 20.0,
                ),
                label: const Text(
                  'Đăng xuất tài khoản',
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w600,
                    color: AppColors.error,
                  ),
                ),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(double.infinity, 50.0),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12.0),
                  ),
                  side: const BorderSide(color: Color(0xFFFCA5A5), width: 1.2),
                  backgroundColor: const Color(0xFFFEF2F2),
                ),
              ),

              const SizedBox(height: 80.0), // Đệm đáy cho Bottom Nav Bar
            ],
          );
        },
      ),
    );
  }

  Widget _buildSectionHeader(String title) {
    return Padding(
      padding: const EdgeInsets.only(left: 4.0, bottom: 8.0),
      child: Text(
        title,
        style: const TextStyle(
          fontSize: 13.5,
          fontWeight: FontWeight.bold,
          color: AppColors.textSecondary,
        ),
      ),
    );
  }

  String _cleanDeviceName(String name) {
    return name
        .replaceAll(RegExp(r'\s*\([0-9a-fA-F-]{6,36}\)$'), '')
        .replaceAll('Android Device', 'Thiết bị Android')
        .replaceAll('iOS Device', 'Thiết bị iOS');
  }

  Widget _buildSessionTile(SessionModel session) {
    final cleanDeviceName = _cleanDeviceName(session.deviceName);
    return ListTile(
      titleAlignment: ListTileTitleAlignment.center,
      leading: CircleAvatar(
        backgroundColor: session.isCurrent
            ? AppColors.success.withValues(alpha: 0.12)
            : AppColors.primarySoft,
        child: Icon(
          session.platform.contains('macOS') ||
                  session.platform.contains('Chrome')
              ? Icons.laptop_mac_rounded
              : Icons.smartphone_rounded,
          color: session.isCurrent ? AppColors.success : AppColors.primary,
          size: 20.0,
        ),
      ),
      title: Row(
        children: [
          Flexible(
            child: Text(
              cleanDeviceName,
              style: const TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
              ),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (session.isCurrent) ...[
            const SizedBox(width: 6.0),
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: 6.0,
                vertical: 2.0,
              ),
              decoration: BoxDecoration(
                color: AppColors.success.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(8.0),
              ),
              child: const Text(
                'Thiết bị này',
                style: TextStyle(
                  fontSize: 10.0,
                  fontWeight: FontWeight.w700,
                  color: AppColors.success,
                ),
              ),
            ),
          ],
        ],
      ),
      subtitle: Text(
        '${session.platform}\n${session.location} • ${session.ipAddress}',
        style: const TextStyle(
          fontSize: 11.5,
          color: AppColors.textSecondary,
          height: 1.3,
        ),
      ),
      isThreeLine: true,
      trailing: session.isCurrent
          ? null
          : TextButton(
              onPressed: () => _confirmRevokeSession(session),
              style: TextButton.styleFrom(
                foregroundColor: AppColors.error,
                padding: const EdgeInsets.symmetric(horizontal: 10.0),
              ),
              child: const Text(
                'Thu hồi',
                style: TextStyle(fontSize: 12.0, fontWeight: FontWeight.w600),
              ),
            ),
    );
  }

  Widget _buildCard(List<Widget> children) {
    return Material(
      color: AppColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14.0),
        side: const BorderSide(color: AppColors.border),
      ),
      child: Column(children: children),
    );
  }
}
