import 'package:flutter/material.dart';

import '../../controllers/auth_controller.dart';
import '../../controllers/credit_profile_controller.dart';
import '../../controllers/loan_controller.dart';
import '../../models/user_model.dart';
import '../../routes/app_router.dart';
import '../../screens/main_shell_screen.dart';
import '../../service_locator.dart';
import '../../services/image_upload_service.dart';
import '../../widgets/widget.dart';

/// Màn hình Quản lý Hồ sơ Cá nhân & Năng lực Tài chính (ProfileScreen)
/// Thiết kế chuẩn FinTech không hardcode dữ liệu: Mọi thông tin phản ánh trực tiếp
/// từ UserModel & LoanController, sẵn sàng kết nối API Backend thực tế.
class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _syncProfileData();
    });
  }

  Future<void> _syncProfileData() async {
    try {
      final loanController = sl<LoanController>();

      await Future.wait([
        loanController.fetchCollaterals(),
        if (loanController.loans.isEmpty) loanController.fetchLoans(),
      ]);
    } catch (_) {
      // Bỏ qua lỗi mạng/tạm thời khi đồng bộ nền để không chặn hiển thị hồ sơ
    }
  }

  // Tiện ích format tiền tệ VNĐ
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

  // Tiện ích che bảo mật số CCCD: 0792 0100 ****
  String _maskIdCard(String idCard) {
    final clean = idCard.replaceAll(' ', '');
    if (clean.length < 8) {
      return idCard;
    }
    final firstPart = clean.substring(0, 4);
    final midPart = clean.substring(4, clean.length >= 8 ? 8 : clean.length);
    return '$firstPart $midPart ****';
  }

  @override
  Widget build(BuildContext context) {
    final authController = sl<AuthController>();
    final loanController = sl<LoanController>();
    final creditProfileController = sl<CreditProfileController>();

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.surface,
        elevation: 0,
        automaticallyImplyLeading: false,
        title: const Text(
          'Hồ sơ cá nhân',
          style: TextStyle(
            fontSize: 18.0,
            fontWeight: FontWeight.w700,
            color: AppColors.textPrimary,
          ),
        ),
      ),
      body: ListenableBuilder(
        listenable: Listenable.merge([
          authController,
          loanController,
          creditProfileController,
        ]),
        builder: (context, _) {
          final user = authController.currentUser;
          if (user == null ||
              (loanController.errorMessage != null &&
                  loanController.loans.isEmpty &&
                  loanController.portfolioCollaterals.isEmpty &&
                  !loanController.isLoading)) {
            return ConnectionErrorView(
              message: loanController.errorMessage,
              onRetry: _syncProfileData,
            );
          }
          final String initialLetter = (user.fullName.isNotEmpty)
              ? user.fullName.substring(0, 1).toUpperCase()
              : 'U';

          return RefreshIndicator(
            onRefresh: _syncProfileData,
            color: AppColors.primary,
            child: SingleChildScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.symmetric(
                horizontal: 16.0,
                vertical: 14.0,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // 1. Thẻ Header Cá Nhân & Định Danh eKYC C06
                  _buildProfileHeaderCard(user, initialLetter),
                  const SizedBox(height: 16.0),

                  // 2. Thước đo Tài Chính Tóm Tắt (3 Chỉ số Vàng Tính Toán Thực Tế)
                  _buildQuickFinancialMetrics(user, loanController),
                  const SizedBox(height: 20.0),

                  // 3. Khối Thông Tin Định Danh Pháp Lý (Legal Identity)
                  _buildSectionTitle(
                    title: 'Thông tin định danh pháp lý',
                    actionText: 'Chỉnh sửa',
                    onAction: () => EditContactSheet.show(
                      context,
                      authController: authController,
                      user: user,
                    ),
                  ),
                  const SizedBox(height: 8.0),
                  _buildLegalIdentityCard(user),
                  const SizedBox(height: 20.0),

                  // 4. Khối Năng Lực Tài Chính & Thu Nhập Thẩm Định
                  _buildSectionTitle(
                    title: 'Hồ sơ năng lực tài chính & Thu nhập',
                    actionText: 'Cập nhật',
                    onAction: () => EditIncomeSheet.show(
                      context,
                      authController: authController,
                      user: user,
                    ),
                  ),
                  const SizedBox(height: 8.0),
                  _buildFinancialCapabilityCard(user, loanController),
                  const SizedBox(height: 20.0),

                  // 6. Khối Sức Khỏe Tín Dụng & Xếp Hạng CIC
                  _buildSectionTitle(
                    title: 'Hồ sơ tín nhiệm tín dụng CIC',
                    actionText: user.cicScore != null
                        ? 'Xem báo cáo'
                        : 'Tra cứu ngay',
                    onAction: () => MainShellScreen.switchTab(context, 3),
                  ),
                  const SizedBox(height: 8.0),
                  _buildCreditHealthSnapshotCard(context, user, loanController),
                  const SizedBox(height: 20.0),

                  // 7. Khối Quản Lý Hồ Sơ & Bảo Mật Cá Nhân
                  const Text(
                    'Hành động & Bảo mật hồ sơ',
                    style: TextStyle(
                      fontSize: 14.0,
                      fontWeight: FontWeight.bold,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 8.0),
                  _buildSecurityActionsCard(context, authController, user),

                  const SizedBox(
                    height: 100.0,
                  ), // Đệm an toàn cho Bottom Nav Bar
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  // ================= CÁC WIDGET THÀNH PHẦN CHI TIẾT =================

  Widget _buildSectionTitle({
    required String title,
    required String actionText,
    required VoidCallback onAction,
  }) {
    return Row(
      children: [
        Expanded(
          child: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 14.5,
              fontWeight: FontWeight.w700,
              color: AppColors.textPrimary,
            ),
          ),
        ),
        const SizedBox(width: 8.0),
        TextButton(
          onPressed: onAction,
          style: TextButton.styleFrom(
            padding: EdgeInsets.zero,
            minimumSize: Size.zero,
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            foregroundColor: AppColors.primary,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                actionText,
                style: const TextStyle(
                  fontSize: 13.0,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(width: 2.0),
              const Icon(Icons.arrow_forward_ios_rounded, size: 11.0),
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _handleUpdateAvatar(UserModel? user) async {
    final imageUploadService = sl<ImageUploadService>();

    final result = await imageUploadService.pickAndUploadImage(
      context,
      folder: 'avatars',
      filePrefix: 'avatar',
      isPublic: true,
      title: 'Cập nhật ảnh đại diện',
    );

    if (!mounted || result == null) return;

    if (result.isSuccess) {
      await sl<AuthController>().fetchProfile();
      if (!mounted) return;
      AppSnackBar.showSuccess(context, 'Cập nhật ảnh đại diện thành công!');
    } else if (!result.isSuccess && result.errorMessage != null) {
      AppSnackBar.showError(context, result.errorMessage!);
    }
  }

  // 1. Header Card: Định danh eKYC C06 & Thông tin Khách hàng
  Widget _buildProfileHeaderCard(UserModel? user, String initialLetter) {
    final isVerified = user?.isEkycVerified ?? false;
    final String tier = user?.membershipTier.toUpperCase() ?? 'STANDARD';

    Color tierColor = AppColors.primary;
    String tierLabel = 'Thành viên mới';
    IconData tierIcon = Icons.person_rounded;

    if (tier == 'GOLD') {
      tierColor = const Color(0xFFD97706);
      tierLabel = 'Gold Member';
      tierIcon = Icons.workspace_premium_rounded;
    } else if (tier == 'PLATINUM') {
      tierColor = const Color(0xFF6366F1);
      tierLabel = 'Platinum Member';
      tierIcon = Icons.diamond_rounded;
    }

    return Container(
      padding: const EdgeInsets.all(16.0),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16.0),
        border: Border.all(color: AppColors.border),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.03),
            blurRadius: 10.0,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        children: [
          Row(
            children: [
              InkWell(
                onTap: () => _handleUpdateAvatar(user),
                borderRadius: BorderRadius.circular(34.0),
                child: Stack(
                  children: [
                    CircleAvatar(
                      radius: 34.0,
                      backgroundColor: AppColors.primarySoft,
                      child:
                          (user?.avatarUrl != null &&
                              user!.avatarUrl!.isNotEmpty)
                          ? ClipOval(
                              child: Image.network(
                                user.avatarUrl!,
                                width: 68.0,
                                height: 68.0,
                                fit: BoxFit.cover,
                                errorBuilder: (context, error, stackTrace) =>
                                    Text(
                                      initialLetter,
                                      style: const TextStyle(
                                        fontSize: 28.0,
                                        fontWeight: FontWeight.bold,
                                        color: AppColors.primary,
                                      ),
                                    ),
                              ),
                            )
                          : Text(
                              initialLetter,
                              style: const TextStyle(
                                fontSize: 28.0,
                                fontWeight: FontWeight.bold,
                                color: AppColors.primary,
                              ),
                            ),
                    ),
                    Positioned(
                      right: 0,
                      bottom: 0,
                      child: Container(
                        padding: const EdgeInsets.all(4.0),
                        decoration: const BoxDecoration(
                          color: AppColors.primary,
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          Icons.camera_alt_rounded,
                          color: Colors.white,
                          size: 13.0,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 16.0),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      (user?.fullName.isNotEmpty == true)
                          ? user!.fullName
                          : 'Khách hàng FinCredit',
                      style: const TextStyle(
                        fontSize: 17.5,
                        fontWeight: FontWeight.bold,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2.0),
                    Text(
                      'Mã định danh: FC-${user?.userId ?? 0}',
                      style: const TextStyle(
                        fontSize: 12.0,
                        color: AppColors.textSecondary,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 6.0),
                    Wrap(
                      spacing: 6.0,
                      runSpacing: 4.0,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8.0,
                            vertical: 3.0,
                          ),
                          decoration: BoxDecoration(
                            color: isVerified
                                ? AppColors.success.withValues(alpha: 0.12)
                                : const Color(0xFFFEF3C7),
                            borderRadius: BorderRadius.circular(8.0),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                isVerified
                                    ? Icons.verified_user_rounded
                                    : Icons.shield_outlined,
                                size: 12.0,
                                color: isVerified
                                    ? AppColors.success
                                    : const Color(0xFFD97706),
                              ),
                              const SizedBox(width: 4.0),
                              Flexible(
                                child: Text(
                                  isVerified
                                      ? 'Đã xác thực eKYC ${user?.ekycTier ?? "C06"}'
                                      : 'Chưa xác thực eKYC',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w700,
                                    color: isVerified
                                        ? AppColors.success
                                        : const Color(0xFFD97706),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8.0,
                            vertical: 3.0,
                          ),
                          decoration: BoxDecoration(
                            color: tierColor.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(8.0),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(tierIcon, size: 12.0, color: tierColor),
                              const SizedBox(width: 4.0),
                              Flexible(
                                child: Text(
                                  tierLabel,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w700,
                                    color: tierColor,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // 2. Thước đo Tài Chính Tóm Tắt (3 Chỉ số Vàng Tính Toán Thực Tế)
  Widget _buildQuickFinancialMetrics(
    UserModel? user,
    LoanController loanController,
  ) {
    final creditProfileController = sl<CreditProfileController>();
    final loadedProfile = creditProfileController.creditProfile;
    final matchingProfile =
        (loadedProfile != null &&
            user != null &&
            loadedProfile.userId == user.userId)
        ? loadedProfile
        : null;
    final bool hasNoLoanData =
        creditProfileController.isEmptyState || loanController.allLoans.isEmpty;
    final int? score = hasNoLoanData
        ? null
        : (matchingProfile != null
              ? matchingProfile.creditScore
              : user?.cicScore);
    String scoreVal = 'Chưa có';
    String scoreSub = 'Bấm để tra cứu';
    Color scoreColor = AppColors.textSecondary;

    if (score != null) {
      scoreVal = '$score / 850';
      if (score >= 750) {
        scoreSub = 'Hạng 1 • Xuất sắc';
        scoreColor = const Color(0xFF16A34A);
      } else if (score >= 680) {
        scoreSub = 'Hạng 2 • Rất tốt';
        scoreColor = const Color(0xFF059669);
      } else if (score >= 580) {
        scoreSub = 'Hạng 3 • Khá';
        scoreColor = const Color(0xFF059669);
      } else if (score >= 450) {
        scoreSub = 'Hạng 4 • Trung bình';
        scoreColor = const Color(0xFFD97706);
      } else {
        scoreSub = 'Hạng 5 • Cần cải thiện';
        scoreColor = const Color(0xFFDC2626);
      }
    }

    // 2. Tỷ lệ gánh nặng nợ DTI: ưu tiên dữ liệu chuẩn từ Backend CreditProfile (khớp userId), fallback ước tính từ khoản vay ACTIVE/OVERDUE
    final double? backendDti = matchingProfile?.dtiRatio;
    final activeLoans = loanController.allLoans
        .where((l) => l.isActive || l.isOverdue)
        .toList();
    final monthlyRepayment = activeLoans.fold<double>(
      0.0,
      (sum, l) => sum + l.monthlyInstallmentEstimate,
    );
    final income = user?.monthlyIncome ?? 0.0;

    String dtiVal;
    String dtiSub;
    Color dtiColor;

    if (backendDti != null) {
      final dtiPct = backendDti * 100;
      dtiVal = '${dtiPct.toStringAsFixed(1)}%';
      if (dtiPct <= 35) {
        dtiSub = 'An toàn (<= 35%)';
        dtiColor = const Color(0xFF0284C7);
      } else if (dtiPct <= 50) {
        dtiSub = 'Cần chú ý (35–50%)';
        dtiColor = const Color(0xFFD97706);
      } else {
        dtiSub = 'Rủi ro cao (> 50%)';
        dtiColor = const Color(0xFFDC2626);
      }
    } else if (income > 0 && monthlyRepayment > 0) {
      final dti = (monthlyRepayment / income * 100);
      dtiVal = '${dti.toStringAsFixed(1)}%';
      if (dti <= 35) {
        dtiSub = 'An toàn (<= 35%)';
        dtiColor = const Color(0xFF0284C7);
      } else if (dti <= 50) {
        dtiSub = 'Cần chú ý (35–50%)';
        dtiColor = const Color(0xFFD97706);
      } else {
        dtiSub = 'Rủi ro cao (> 50%)';
        dtiColor = const Color(0xFFDC2626);
      }
    } else if (income > 0 && monthlyRepayment == 0) {
      dtiVal = '0%';
      dtiSub = 'Không có dư nợ';
      dtiColor = const Color(0xFF059669);
    } else {
      dtiVal = 'Chưa tính';
      dtiSub = 'Chưa cập nhật';
      dtiColor = AppColors.textSecondary;
    }

    // 3. Thu nhập thực tế
    final String incomeVal =
        (user?.monthlyIncome != null && user!.monthlyIncome! > 0)
        ? _formatCurrency(user.monthlyIncome!)
        : 'Chưa cập nhật';
    final String incomeSub =
        (user?.monthlyIncome != null && user!.monthlyIncome! > 0)
        ? 'Đã xác minh'
        : 'Chưa xác minh';
    final Color incomeColor =
        (user?.monthlyIncome != null && user!.monthlyIncome! > 0)
        ? AppColors.primary
        : AppColors.textSecondary;

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: _buildMetricTile(
              title: 'Điểm tín dụng',
              value: scoreVal,
              subtext: scoreSub,
              icon: Icons.shield_rounded,
              color: scoreColor,
            ),
          ),
          const SizedBox(width: 8.0),
          Expanded(
            child: _buildMetricTile(
              title: 'Gánh nặng nợ (DTI)',
              value: dtiVal,
              subtext: dtiSub,
              icon: Icons.pie_chart_rounded,
              color: dtiColor,
            ),
          ),
          const SizedBox(width: 8.0),
          Expanded(
            child: _buildMetricTile(
              title: 'Thu nhập/tháng',
              value: incomeVal,
              subtext: incomeSub,
              icon: Icons.account_balance_wallet_rounded,
              color: incomeColor,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMetricTile({
    required String title,
    required String value,
    required String subtext,
    required IconData icon,
    required Color color,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8.0, vertical: 12.0),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14.0),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            children: [
              Icon(icon, size: 15.0, color: color),
              const SizedBox(width: 4.0),
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    title,
                    style: const TextStyle(
                      fontSize: 11.0,
                      color: AppColors.textSecondary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6.0),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              style: const TextStyle(
                fontSize: 14.0,
                fontWeight: FontWeight.w800,
                color: AppColors.textPrimary,
              ),
            ),
          ),
          const SizedBox(height: 2.0),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              subtext,
              style: TextStyle(
                fontSize: 9.5,
                fontWeight: FontWeight.w600,
                color: color,
              ),
            ),
          ),
        ],
      ),
    );
  }

  // 3. Khối Thông Tin Định Danh Pháp Lý (Legal Identity)
  Widget _buildLegalIdentityCard(UserModel? user) {
    final idCard = user?.idCardNumber;
    final address = user?.address;
    final phone = user?.phone;
    final isVerified = user?.isEkycVerified ?? false;

    return _buildCard([
      _buildInfoRow(
        icon: Icons.badge_outlined,
        label: 'Số CCCD gắn chip',
        value: (idCard != null && idCard.isNotEmpty)
            ? _maskIdCard(idCard)
            : 'Chưa cập nhật CCCD',
        badgeText: (idCard != null && idCard.isNotEmpty)
            ? (isVerified ? 'Hợp lệ' : 'Chưa đối soát')
            : 'Cần bổ sung',
        badgeColor: (idCard != null && idCard.isNotEmpty)
            ? (isVerified ? AppColors.success : const Color(0xFFD97706))
            : const Color(0xFFD97706),
      ),
      const Divider(height: 1.0, indent: 44.0),
      _buildInfoRow(
        icon: Icons.cake_outlined,
        label: 'Ngày sinh',
        value: user?.dateOfBirth != null
            ? '${user!.dateOfBirth!.day.toString().padLeft(2, '0')}/${user.dateOfBirth!.month.toString().padLeft(2, '0')}/${user.dateOfBirth!.year}'
            : 'Chưa cập nhật',
      ),
      const Divider(height: 1.0, indent: 44.0),
      _buildInfoRow(
        icon: Icons.phone_android_rounded,
        label: 'Số điện thoại liên hệ',
        value: (phone != null && phone.isNotEmpty) ? phone : 'Chưa cập nhật',
      ),
      const Divider(height: 1.0, indent: 44.0),
      _buildInfoRow(
        icon: Icons.email_outlined,
        label: 'Email nhận thông báo pháp lý',
        value: user?.email ?? 'Chưa cập nhật',
      ),
      const Divider(height: 1.0, indent: 44.0),
      _buildInfoRow(
        icon: Icons.location_on_outlined,
        label: 'Địa chỉ thường trú',
        value: (address != null && address.isNotEmpty)
            ? address
            : 'Chưa cập nhật địa chỉ',
        badgeText: (address != null && address.isNotEmpty)
            ? null
            : 'Cần bổ sung',
        badgeColor: const Color(0xFFD97706),
      ),
    ]);
  }

  // 4. Khối Năng Lực Tài Chính & Thu Nhập Thẩm Định
  Widget _buildFinancialCapabilityCard(
    UserModel? user,
    LoanController loanController,
  ) {
    final income = user?.monthlyIncome;
    final occupation = user?.occupation;
    final workplace = user?.workplace;
    final contractType = user?.contractType;
    final totalCollateral = loanController.portfolioCollateralValue;
    final collateralCount = loanController.portfolioCollaterals.length;

    return _buildCard([
      _buildInfoRow(
        icon: Icons.attach_money_rounded,
        label: 'Thu nhập ròng hàng tháng',
        value: (income != null && income > 0)
            ? _formatCurrency(income)
            : 'Chưa cập nhật',
        badgeText: (income != null && income > 0)
            ? 'Đã đối soát'
            : 'Chưa xác minh',
        badgeColor: (income != null && income > 0)
            ? AppColors.success
            : AppColors.textSecondary,
      ),
      const Divider(height: 1.0, indent: 44.0),
      _buildInfoRow(
        icon: Icons.work_outline_rounded,
        label: 'Nghề nghiệp & Vị trí',
        value: (occupation != null && occupation.isNotEmpty)
            ? occupation
            : 'Chưa cập nhật',
      ),
      const Divider(height: 1.0, indent: 44.0),
      _buildInfoRow(
        icon: Icons.business_rounded,
        label: 'Cơ quan / Nơi công tác',
        value: (workplace != null && workplace.isNotEmpty)
            ? workplace
            : 'Chưa cập nhật',
      ),
      const Divider(height: 1.0, indent: 44.0),
      _buildInfoRow(
        icon: Icons.description_outlined,
        label: 'Hợp đồng lao động',
        value: (contractType != null && contractType.isNotEmpty)
            ? contractType
            : 'Chưa cập nhật',
      ),
      const Divider(height: 1.0, indent: 44.0),
      _buildInfoRow(
        icon: Icons.apartment_rounded,
        label: 'Tổng giá trị tài sản thế chấp',
        value: totalCollateral > 0
            ? _formatCurrency(totalCollateral)
            : '0 đ (Chưa có tài sản thế chấp)',
        badgeText: totalCollateral > 0 ? '$collateralCount tài sản' : null,
        badgeColor: AppColors.primary,
      ),
    ]);
  }

  // 6. Khối Sức Khỏe Tín Dụng & Xếp Hạng CIC
  Widget _buildCreditHealthSnapshotCard(
    BuildContext context,
    UserModel? user,
    LoanController loanController,
  ) {
    final creditProfileController = sl<CreditProfileController>();
    final loanController = sl<LoanController>();
    final loadedProfile = creditProfileController.creditProfile;
    final bool hasNoLoanData =
        creditProfileController.isEmptyState || loanController.allLoans.isEmpty;
    final int? score = hasNoLoanData
        ? null
        : ((loadedProfile != null &&
                  user != null &&
                  loadedProfile.userId == user.userId)
              ? loadedProfile.creditScore
              : user?.cicScore);

    if (score == null) {
      return Container(
        padding: const EdgeInsets.all(16.0),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            colors: [Color(0xFF0F172A), Color(0xFF1E293B)],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: BorderRadius.circular(16.0),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.15),
              blurRadius: 10.0,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Row(
                  children: [
                    Icon(
                      Icons.security_rounded,
                      color: Color(0xFF38BDF8),
                      size: 20.0,
                    ),
                    SizedBox(width: 8.0),
                    Text(
                      'Điểm Tín Dụng Quốc Gia (CIC)',
                      style: TextStyle(
                        fontSize: 14.0,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      ),
                    ),
                  ],
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8.0,
                    vertical: 3.0,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.amber.withValues(alpha: 0.2),
                    borderRadius: BorderRadius.circular(8.0),
                  ),
                  child: const Text(
                    'Chưa có báo cáo',
                    style: TextStyle(
                      fontSize: 11.0,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFFFBBF24),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14.0),
            const Text(
              'Bạn chưa có báo cáo điểm tín dụng quốc gia. Tra cứu ngay để xem xếp hạng tín nhiệm và hạn mức khả dụng.',
              style: TextStyle(
                fontSize: 12.0,
                color: Color(0xFFCBD5E1),
                height: 1.35,
              ),
            ),
            const SizedBox(height: 14.0),
            InkWell(
              onTap: () => MainShellScreen.switchTab(context, 3),
              borderRadius: BorderRadius.circular(8.0),
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Tra cứu điểm tín nhiệm CIC ngay',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF38BDF8),
                    ),
                  ),
                  SizedBox(width: 4.0),
                  Icon(
                    Icons.arrow_forward_rounded,
                    size: 14.0,
                    color: Color(0xFF38BDF8),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    String riskLabel;
    Color riskColor;
    if (score >= 750) {
      riskLabel = 'Hạng 1 - Xuất sắc';
      riskColor = const Color(0xFF4ADE80);
    } else if (score >= 680) {
      riskLabel = 'Hạng 2 - Rất tốt';
      riskColor = const Color(0xFF34D399);
    } else if (score >= 580) {
      riskLabel = 'Hạng 3 - Khá';
      riskColor = const Color(0xFFFBBF24);
    } else if (score >= 450) {
      riskLabel = 'Hạng 4 - Trung bình';
      riskColor = const Color(0xFFFB923C);
    } else {
      riskLabel = 'Hạng 5 - Cần cải thiện';
      riskColor = const Color(0xFFF87171);
    }

    return Container(
      padding: const EdgeInsets.all(16.0),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF0F172A), Color(0xFF1E293B)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(16.0),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.15),
            blurRadius: 10.0,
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
                      color: Color(0xFF38BDF8),
                      size: 20.0,
                    ),
                    SizedBox(width: 8.0),
                    Expanded(
                      child: Text(
                        'Điểm Tín Dụng Quốc Gia (CIC)',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14.0,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8.0),
              Flexible(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8.0,
                    vertical: 3.0,
                  ),
                  decoration: BoxDecoration(
                    color: riskColor.withValues(alpha: 0.2),
                    borderRadius: BorderRadius.circular(8.0),
                  ),
                  child: Text(
                    riskLabel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11.0,
                      fontWeight: FontWeight.w700,
                      color: riskColor,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12.0),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Text(
                  '$score',
                  style: const TextStyle(
                    fontSize: 32.0,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(width: 6.0),
                const Text(
                  '/ 850 điểm',
                  style: TextStyle(
                    fontSize: 14.0,
                    color: Color(0xFF94A3B8),
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8.0),
          const Text(
            'Lịch sử tín dụng được đồng bộ từ Trung tâm Thông tin Tín dụng Quốc gia (CIC).',
            style: TextStyle(
              fontSize: 11.5,
              color: Color(0xFFCBD5E1),
              height: 1.35,
            ),
          ),
          const SizedBox(height: 12.0),
          InkWell(
            onTap: () => MainShellScreen.switchTab(context, 3),
            borderRadius: BorderRadius.circular(8.0),
            child: const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: Text(
                    'Mở chi tiết phân tích tín dụng chuyên sâu',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.0,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF38BDF8),
                    ),
                  ),
                ),
                SizedBox(width: 4.0),
                Icon(
                  Icons.arrow_forward_rounded,
                  size: 14.0,
                  color: Color(0xFF38BDF8),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // 7. Khối Quản Lý Hồ Sơ & Bảo Mật Cá Nhân
  Widget _buildSecurityActionsCard(
    BuildContext context,
    AuthController authController,
    UserModel? user,
  ) {
    final isVerified = user?.isEkycVerified ?? false;

    return _buildCard([
      _buildMenuItem(
        icon: Icons.lock_outline_rounded,
        iconColor: AppColors.primary,
        title: 'Đổi mật khẩu tài khoản',
        subtitle: 'Cập nhật mật khẩu định kỳ với bộ đo độ mạnh bảo mật',
        onTap: () =>
            ChangePasswordSheet.show(context, authController: authController),
      ),
      const Divider(height: 1.0, indent: 56.0),
      _buildMenuItem(
        icon: Icons.document_scanner_outlined,
        iconColor: const Color(0xFFD97706),
        title: 'Quản lý tài sản thế chấp & OCR',
        subtitle: 'Bóc tách hợp đồng tín dụng và định giá tài sản bảo đảm',
        onTap: () {
          Navigator.pushNamed(context, AppRouter.loanCollateralOcr);
        },
      ),
      const Divider(height: 1.0, indent: 56.0),
      _buildMenuItem(
        icon: Icons.file_download_outlined,
        iconColor: const Color(0xFF0284C7),
        title: 'Xuất hồ sơ năng lực tài chính (PDF)',
        subtitle: 'Tải bản tóm tắt hồ sơ tín dụng có xác thực số FinCredit',
        onTap: () => FinancialProfilePdfHelper.export(
          context,
          authController: authController,
          user: user,
        ),
      ),
      const Divider(height: 1.0, indent: 56.0),
      _buildMenuItem(
        icon: Icons.verified_outlined,
        iconColor: isVerified ? AppColors.success : const Color(0xFFD97706),
        title: 'Yêu cầu cập nhật định danh eKYC',
        subtitle: isVerified
            ? 'Hồ sơ eKYC ${user?.ekycTier ?? "C06"} đang có hiệu lực. Xác thực lại khi có thay đổi CCCD.'
            : 'Chưa xác thực CCCD gắn chip NFC. Chạm để tiến hành định danh.',
        onTap: () => EkycVerificationSheet.show(
          context,
          authController: authController,
          user: user,
        ),
      ),
    ]);
  }

  // Tiện ích render 1 dòng thông tin
  Widget _buildInfoRow({
    required IconData icon,
    required String label,
    required String value,
    String? badgeText,
    Color? badgeColor,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 12.0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 20.0, color: AppColors.primary),
          const SizedBox(width: 12.0),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: const TextStyle(
                    fontSize: 11.5,
                    color: AppColors.textSecondary,
                  ),
                ),
                const SizedBox(height: 3.0),
                Text(
                  value,
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textPrimary,
                  ),
                ),
              ],
            ),
          ),
          if (badgeText != null) ...[
            const SizedBox(width: 8.0),
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: 8.0,
                vertical: 3.0,
              ),
              decoration: BoxDecoration(
                color: (badgeColor ?? AppColors.primary).withValues(
                  alpha: 0.12,
                ),
                borderRadius: BorderRadius.circular(6.0),
              ),
              child: Text(
                badgeText,
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                  color: badgeColor ?? AppColors.primary,
                ),
              ),
            ),
          ],
        ],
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
      child: Column(mainAxisSize: MainAxisSize.min, children: children),
    );
  }

  Widget _buildMenuItem({
    required IconData icon,
    required Color iconColor,
    required String title,
    required String subtitle,
    VoidCallback? onTap,
    Widget? trailing,
  }) {
    return ListTile(
      leading: Container(
        padding: const EdgeInsets.all(8.0),
        decoration: BoxDecoration(
          color: iconColor.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(8.0),
        ),
        child: Icon(icon, color: iconColor, size: 20.0),
      ),
      title: Text(
        title,
        style: const TextStyle(
          fontSize: 14.0,
          fontWeight: FontWeight.w600,
          color: AppColors.textPrimary,
        ),
      ),
      subtitle: Text(
        subtitle,
        style: const TextStyle(fontSize: 11.5, color: AppColors.textSecondary),
      ),
      trailing:
          trailing ??
          const Icon(
            Icons.arrow_forward_ios_rounded,
            size: 14.0,
            color: AppColors.textSecondary,
          ),
      onTap: onTap,
    );
  }
}
