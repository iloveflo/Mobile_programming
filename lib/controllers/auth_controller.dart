import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:get_it/get_it.dart';

import '../core/config/app_env.dart';
import '../core/network/api_client.dart';
import '../models/register_request_model.dart';
import '../models/session_model.dart';
import '../models/user_model.dart';
import '../services/push_notification_service.dart';
import '../services/realtime_service.dart';
import '../services/biometric_auth_service.dart';
import '../services/session_storage_service.dart';
import '../repositories/interfaces/auth_repository.dart';
import '../widgets/dev/dev_state_panel.dart';
import 'credit_profile_controller.dart';
import 'credit_report_controller.dart';
import 'debt_strategy_controller.dart';
import 'loan_controller.dart';
import 'payment_schedule_controller.dart';
import 'simulation_controller.dart';

/// Kết quả của thao tác đăng nhập
enum AuthResultState {
  success,
  unverified,
  newDeviceOtpRequired,
  locked,
  invalid,
}

/// Luồng xác thực mã OTP
enum OtpFlow { register, forgotPassword, loginDevice }

/// Bộ điều khiển xác thực người dùng trung tâm (AuthController)
class AuthController extends ChangeNotifier {
  final AuthRepository _authRepository;

  AuthController(this._authRepository);

  // ================= Quản lý Trạng thái =================
  UserModel? _currentUser;
  bool _isLoading = false;
  String? _errorMessage;
  List<SessionModel> _activeSessions = [];

  // ================= Cài đặt & Tùy chọn =================
  bool _rememberMe = true;
  bool _biometricEnabled = true;
  bool _autoLockEnabled = true;

  // ================= Trạng thái OTP & Khóa tài khoản =================
  int _otpCountdown = 105; // 105 giây ~ 01:45
  int _remainingResendAttempts = 3;
  int _failedOtpAttempts = 0;
  Timer? _otpTimer;

  String? _pendingFullName;
  String? _pendingEmail;
  String? _pendingPhone;
  OtpFlow? _pendingFlow;
  DateTime? _lockUntil;

  // ================= Getters =================
  UserModel? get currentUser => _currentUser;
  bool get isAuthenticated => _currentUser != null;
  bool get isLoading => _isLoading;
  String? get errorMessage => _errorMessage;
  List<SessionModel> get activeSessions => List.unmodifiable(_activeSessions);

  bool get rememberMe => _rememberMe;
  bool get biometricEnabled =>
      _currentUser?.isBiometricEnabled ?? _biometricEnabled;
  bool get isBiometricEnabled =>
      _currentUser?.isBiometricEnabled ?? _biometricEnabled;
  bool get autoLockEnabled =>
      _currentUser?.isAutoLockEnabled ?? _autoLockEnabled;
  bool get isAutoLockEnabled =>
      _currentUser?.isAutoLockEnabled ?? _autoLockEnabled;

  int get otpCountdown => _otpCountdown;
  int get remainingResendAttempts => _remainingResendAttempts;
  int get failedOtpAttempts => _failedOtpAttempts;
  String? get pendingFullName => _pendingFullName;
  String? get pendingEmail => _pendingEmail;
  String? get pendingPhone => _pendingPhone;
  OtpFlow? get pendingFlow => _pendingFlow;

  /// Hiển thị thời gian đếm ngược dạng MM:SS (ví dụ 01:45)
  String get formattedCountdown {
    final minutes = (_otpCountdown ~/ 60).toString().padLeft(2, '0');
    final seconds = (_otpCountdown % 60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }

  /// Cho phép gửi lại mã khi hết thời gian đếm ngược và còn lượt gửi
  bool get canResendOtp => _otpCountdown == 0 && _remainingResendAttempts > 0;

  /// Kiểm tra tài khoản có đang bị khóa hay không
  bool get isAccountLocked =>
      _lockUntil != null && DateTime.now().isBefore(_lockUntil!);

  /// Số phút còn lại trước khi tài khoản được mở khóa
  int get lockRemainingMinutes {
    if (!isAccountLocked || _lockUntil == null) return 0;
    final diff = _lockUntil!.difference(DateTime.now()).inMinutes;
    return diff <= 0 ? 1 : diff + 1;
  }

  // ================= Mutators / Setters =================
  void setRememberMe(bool value) {
    _rememberMe = value;
    notifyListeners();
  }

  Future<void> _registerBiometricForUser(UserModel user) async {
    if (!GetIt.I.isRegistered<SessionStorageService>() ||
        !GetIt.I.isRegistered<BiometricAuthService>()) {
      return;
    }
    final sessionStorage = GetIt.I<SessionStorageService>();
    final bioService = GetIt.I<BiometricAuthService>();
    final deviceId = sessionStorage.getOrCreateDeviceId();
    final publicKey = await bioService.generateBiometricPublicKey();
    if (publicKey != null && publicKey.isNotEmpty) {
      await _authRepository.registerBiometric(
        deviceId: deviceId,
        publicKey: publicKey,
      );
    }
    await sessionStorage.saveBiometricBinding(
      identifier: user.email,
      fullName: user.fullName,
      userId: user.userId,
    );
  }

  Future<bool> setBiometricEnabled(bool value) async {
    _biometricEnabled = value;
    if (_currentUser != null) {
      _currentUser = _currentUser!.copyWith(isBiometricEnabled: value);
      notifyListeners();
      try {
        final updated = await _authRepository.updateSecuritySettings(
          isBiometricEnabled: value,
        );
        if (_currentUser != null) {
          _currentUser = updated;
        }
        if (value) {
          await _registerBiometricForUser(updated);
        } else {
          if (GetIt.I.isRegistered<SessionStorageService>()) {
            final sessionStorage = GetIt.I<SessionStorageService>();
            final deviceId = sessionStorage.getOrCreateDeviceId();
            try {
              await _authRepository.revokeBiometric(deviceId: deviceId);
            } catch (_) {}
            await sessionStorage.clearBiometricBinding();
          }
          if (GetIt.I.isRegistered<BiometricAuthService>()) {
            await GetIt.I<BiometricAuthService>().deleteBiometricKeyPair();
          }
        }
        notifyListeners();
        return true;
      } catch (e) {
        _errorMessage = e.toString().replaceAll('Exception: ', '');
        notifyListeners();
        return false;
      }
    }
    if (!value && GetIt.I.isRegistered<SessionStorageService>()) {
      await GetIt.I<SessionStorageService>().clearBiometricBinding();
    }
    notifyListeners();
    return true;
  }

  /// Đăng nhập bằng chữ ký ECDSA sinh trắc học (Challenge-Response, không lưu mật khẩu)
  Future<AuthResultState> loginWithBiometric({bool? rememberMe}) async {
    if (!GetIt.I.isRegistered<SessionStorageService>() ||
        !GetIt.I.isRegistered<BiometricAuthService>()) {
      _errorMessage = 'Dịch vụ sinh trắc học chưa sẵn sàng.';
      notifyListeners();
      return AuthResultState.invalid;
    }
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    final shouldRemember = rememberMe ?? _rememberMe;
    final sessionStorage = GetIt.I<SessionStorageService>();
    final bioService = GetIt.I<BiometricAuthService>();
    final deviceId = sessionStorage.getOrCreateDeviceId();

    try {
      final challenge = await _authRepository.requestBiometricChallenge(
        deviceId: deviceId,
      );
      final signature = await bioService.signBiometricChallenge(challenge);
      if (signature == null || signature.isEmpty) {
        throw const InvalidCredentialsException(
          'Khóa sinh trắc học trên thiết bị chưa được thiết lập. Vui lòng đăng nhập bằng mật khẩu.',
        );
      }
      final user = await _authRepository.verifyBiometricLogin(
        deviceId: deviceId,
        challenge: challenge,
        signature: signature,
        rememberMe: shouldRemember,
      );
      _currentUser = user;
      _biometricEnabled = user.isBiometricEnabled;
      _autoLockEnabled = user.isAutoLockEnabled;
      _failedOtpAttempts = 0;
      await sessionStorage.saveBiometricBinding(
        identifier: user.email,
        fullName: user.fullName,
        userId: user.userId,
      );
      await loadSessions();

      _isLoading = false;
      notifyListeners();
      return AuthResultState.success;
    } on AccountLockedException catch (e) {
      _isLoading = false;
      _lockUntil =
          e.lockUntil ?? DateTime.now().add(const Duration(minutes: 15));
      _errorMessage = e.message;
      notifyListeners();
      return AuthResultState.locked;
    } on InvalidCredentialsException catch (e) {
      _isLoading = false;
      _errorMessage = e.message;
      await sessionStorage.clearBiometricBinding();
      await bioService.deleteBiometricKeyPair();
      notifyListeners();
      return AuthResultState.invalid;
    } on NetworkAuthException catch (e) {
      _isLoading = false;
      _errorMessage = e.message;
      notifyListeners();
      return AuthResultState.invalid;
    } catch (e) {
      _isLoading = false;
      _errorMessage = e.toString().replaceAll('Exception: ', '');
      notifyListeners();
      return AuthResultState.invalid;
    }
  }

  Future<bool> setAutoLockEnabled(bool value) async {
    _autoLockEnabled = value;
    if (_currentUser != null) {
      _currentUser = _currentUser!.copyWith(isAutoLockEnabled: value);
      notifyListeners();
      try {
        final updated = await _authRepository.updateSecuritySettings(
          isAutoLockEnabled: value,
        );
        if (_currentUser != null) {
          _currentUser = updated;
          notifyListeners();
        }
        return true;
      } catch (e) {
        _errorMessage = e.toString().replaceAll('Exception: ', '');
        notifyListeners();
        return false;
      }
    }
    notifyListeners();
    return true;
  }

  void clearError() {
    if (_errorMessage != null) {
      _errorMessage = null;
      notifyListeners();
    }
  }

  /// Thiết lập đối tượng UserModel hiện tại (dùng khi fetch profile từ backend hoặc login)
  void setCurrentUser(UserModel? user) {
    _currentUser = user;
    if (user != null) {
      _biometricEnabled = user.isBiometricEnabled;
      _autoLockEnabled = user.isAutoLockEnabled;
    }
    notifyListeners();
  }

  /// Cập nhật thông tin hồ sơ người dùng (thu nhập, họ tên, số điện thoại, nghề nghiệp, cccd, ...)
  void updateCurrentUser({
    String? fullName,
    String? phone,
    double? monthlyIncome,
    DateTime? dateOfBirth,
    String? idCardNumber,
    String? address,
    String? occupation,
    String? workplace,
    String? contractType,
    bool? isEkycVerified,
    String? ekycTier,
    String? membershipTier,
    int? cicScore,
  }) {
    if (_currentUser == null) {
      return;
    }
    _currentUser = _currentUser!.copyWith(
      fullName: fullName,
      phone: phone,
      monthlyIncome: monthlyIncome,
      dateOfBirth: dateOfBirth,
      idCardNumber: idCardNumber,
      address: address,
      occupation: occupation,
      workplace: workplace,
      contractType: contractType,
      isEkycVerified: isEkycVerified,
      ekycTier: ekycTier,
      membershipTier: membershipTier,
      cicScore: cicScore,
      updatedAt: DateTime.now(),
    );
    notifyListeners();

    // Đồng bộ xuống repository (nếu là API thật sẽ cập nhật backend)
    final Map<String, dynamic> patchData = {};
    if (fullName != null) patchData['full_name'] = fullName;
    if (phone != null) patchData['phone'] = phone;
    if (monthlyIncome != null) patchData['monthly_income'] = monthlyIncome;
    if (idCardNumber != null) patchData['id_card_number'] = idCardNumber;
    if (address != null) patchData['address'] = address;
    if (occupation != null) patchData['occupation'] = occupation;
    if (workplace != null) patchData['workplace'] = workplace;
    if (contractType != null) patchData['contract_type'] = contractType;
    if (isEkycVerified != null) patchData['is_ekyc_verified'] = isEkycVerified;
    if (ekycTier != null) patchData['ekyc_tier'] = ekycTier;
    if (membershipTier != null) patchData['membership_tier'] = membershipTier;
    if (cicScore != null) patchData['cic_score'] = cicScore;

    if (patchData.isNotEmpty) {
      final uid = _currentUser?.userId;
      _authRepository
          .updateProfile(patchData)
          .then((_) {
            if (monthlyIncome != null &&
                GetIt.I.isRegistered<CreditProfileController>()) {
              GetIt.I<CreditProfileController>().loadCreditProfile(userId: uid);
            }
          })
          .catchError((_) {});
    }
  }

  /// Khôi phục thông tin người dùng & phiên đăng nhập khi nhấn "Thử lại" hoặc khi backend kết nối lại
  Future<bool> restoreProfileIfNeeded() async {
    if (!AppEnv.useMock &&
        AppEnv.hasFallback &&
        GetIt.I.isRegistered<ApiClient>()) {
      await GetIt.I<ApiClient>().ensureHealthyEndpoint();
    }
    if (_currentUser == null) {
      return await checkSession();
    }
    await fetchProfile();
    return _currentUser != null;
  }

  /// Tải thông tin hồ sơ mới nhất từ backend repository
  Future<void> fetchProfile() async {
    try {
      final profile = await _authRepository.getProfile();
      _currentUser = profile;
      notifyListeners();
    } catch (_) {}
  }

  /// Đồng bộ cập nhật hồ sơ với chờ phản hồi (async await)
  Future<bool> syncProfile(Map<String, dynamic> profileData) async {
    try {
      final updated = await _authRepository.updateProfile(profileData);
      _currentUser = updated;
      notifyListeners();
      if (profileData.containsKey('monthly_income') &&
          GetIt.I.isRegistered<CreditProfileController>()) {
        await GetIt.I<CreditProfileController>().loadCreditProfile(
          userId: updated.userId,
        );
      }
      return true;
    } catch (e) {
      _errorMessage = e.toString().replaceAll('Exception: ', '');
      notifyListeners();
      return false;
    }
  }

  void setPendingVerification({
    String? fullName,
    required String email,
    required String phone,
    required OtpFlow flow,
  }) {
    if (fullName != null && fullName.isNotEmpty) {
      _pendingFullName = fullName;
    }
    _pendingEmail = email;
    _pendingPhone = phone;
    _pendingFlow = flow;
    _startOtpTimer();
    notifyListeners();
  }

  // ================= Nghiệp vụ Xác thực =================

  /// Kiểm tra trạng thái phiên làm việc khi khởi động ứng dụng
  Future<bool> checkSession() async {
    _isLoading = true;
    notifyListeners();

    try {
      final token = await _authRepository.checkSession();

      if (token != null && !token.isExpired) {
        if (_currentUser == null) {
          try {
            _currentUser = await _authRepository.getProfile();
          } catch (_) {}
        }
        if (_activeSessions.isEmpty) {
          await loadSessions();
        }
        _isLoading = false;
        notifyListeners();
        return true;
      }

      _isLoading = false;
      notifyListeners();
      return false;
    } catch (e) {
      _isLoading = false;
      notifyListeners();
      return false;
    }
  }

  /// Đăng nhập tài khoản (hỗ trợ tùy chọn ghi nhớ phiên đăng nhập)
  Future<AuthResultState> login(
    String identifier,
    String password, {
    bool? rememberMe,
  }) async {
    final shouldRemember = rememberMe ?? _rememberMe;
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    // 1. Kiểm tra tài khoản có đang bị khóa hay không
    if (isAccountLocked) {
      _isLoading = false;
      _errorMessage =
          'Tài khoản đang bị tạm khóa. Vui lòng thử lại sau $lockRemainingMinutes phút.';
      notifyListeners();
      return AuthResultState.locked;
    }

    try {
      // 2. Gọi repository xác thực
      final user = await _authRepository.login(
        identifier: identifier,
        password: password,
        rememberMe: shouldRemember,
      );
      _currentUser = user;
      _biometricEnabled = user.isBiometricEnabled;
      _autoLockEnabled = user.isAutoLockEnabled;
      if (user.isBiometricEnabled &&
          GetIt.I.isRegistered<SessionStorageService>()) {
        final existing = await GetIt.I<SessionStorageService>()
            .getBiometricBinding();
        if (existing == null ||
            existing.identifier.toLowerCase() == user.email.toLowerCase()) {
          try {
            await _registerBiometricForUser(user);
          } catch (_) {}
        }
      }
      _failedOtpAttempts = 0;
      await loadSessions();

      _isLoading = false;
      notifyListeners();
      return AuthResultState.success;
    } on AccountLockedException catch (e) {
      _isLoading = false;
      _lockUntil =
          e.lockUntil ?? DateTime.now().add(const Duration(minutes: 15));
      _errorMessage = e.message;
      notifyListeners();
      return AuthResultState.locked;
    } on AccountUnverifiedException catch (e) {
      _isLoading = false;
      _pendingFullName = null;
      _pendingEmail = e.email;
      _pendingPhone = e.phone ?? '0900000001';
      _pendingFlow = OtpFlow.register;
      _startOtpTimer();
      notifyListeners();
      return AuthResultState.unverified;
    } on NewDeviceOtpRequiredException catch (e) {
      _isLoading = false;
      _pendingFullName = null;
      _pendingEmail = e.email;
      _pendingPhone = e.phone;
      _pendingFlow = OtpFlow.loginDevice;
      _failedOtpAttempts = 0;
      _startOtpTimer();
      notifyListeners();
      return AuthResultState.newDeviceOtpRequired;
    } on InvalidCredentialsException catch (e) {
      _isLoading = false;
      _errorMessage = e.message;
      notifyListeners();
      return AuthResultState.invalid;
    } on NetworkAuthException catch (e) {
      _isLoading = false;
      _errorMessage = e.message;
      notifyListeners();
      return AuthResultState.invalid;
    } catch (e) {
      _isLoading = false;
      _errorMessage = e.toString().replaceAll('Exception: ', '');
      notifyListeners();
      return AuthResultState.invalid;
    }
  }

  /// Đăng ký tài khoản mới và bắt đầu luồng xác thực OTP
  Future<bool> register(RegisterRequestModel request) async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      await _authRepository.register(request.toJson());

      _pendingFullName = request.fullName;
      _pendingEmail = request.email;
      _pendingPhone = request.phone;
      _pendingFlow = OtpFlow.register;
      _startOtpTimer();

      _isLoading = false;
      notifyListeners();
      return true;
    } on NetworkAuthException catch (e) {
      _isLoading = false;
      _errorMessage = e.message;
      notifyListeners();
      return false;
    } catch (e) {
      _isLoading = false;
      _errorMessage = e.toString().replaceAll('Exception: ', '');
      notifyListeners();
      return false;
    }
  }

  /// Xác thực mã OTP gửi về điện thoại / email
  Future<bool> verifyOtp(String otp, {required OtpFlow flow}) async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      final flowType = flow == OtpFlow.register
          ? 'REGISTER'
          : (flow == OtpFlow.loginDevice ? 'LOGIN_DEVICE' : 'RESET_PASSWORD');
      final isSuccess = await _authRepository.verifyOtp(
        otp: otp,
        flowType: flowType,
      );

      if (!isSuccess) {
        _failedOtpAttempts++;
        _errorMessage = 'Mã OTP không chính xác. Vui lòng thử lại.';
        _isLoading = false;
        notifyListeners();
        return false;
      }

      // Hủy đồng hồ đếm ngược khi xác thực thành công
      _cancelOtpTimer();

      if (flow == OtpFlow.register || flow == OtpFlow.loginDevice) {
        try {
          _currentUser = await _authRepository.getProfile();
        } catch (_) {
          if (flow == OtpFlow.register) {
            final registeredName =
                (_pendingFullName != null &&
                    _pendingFullName!.trim().isNotEmpty)
                ? _pendingFullName!.trim()
                : 'Khách hàng FinCredit';
            final uid = DateTime.now().millisecondsSinceEpoch;

            _currentUser = UserModel(
              userId: uid,
              fullName: registeredName,
              email: _pendingEmail ?? 'user@fincredit.vn',
              phone: _pendingPhone ?? '0912345678',
              passwordHash: 'secured_hash',
              token: 'jwt_verified_token_$uid',
              createdAt: DateTime.now(),
            );
          }
        }
        if (flow == OtpFlow.register) {
          _biometricEnabled =
              false; // Mới tạo tài khoản -> chưa bật sinh trắc học
        } else if (_currentUser != null) {
          _biometricEnabled = _currentUser!.isBiometricEnabled;
          _autoLockEnabled = _currentUser!.isAutoLockEnabled;
          if (_currentUser!.isBiometricEnabled &&
              GetIt.I.isRegistered<SessionStorageService>()) {
            final existing = await GetIt.I<SessionStorageService>()
                .getBiometricBinding();
            if (existing == null ||
                existing.identifier.toLowerCase() ==
                    _currentUser!.email.toLowerCase()) {
              try {
                await _registerBiometricForUser(_currentUser!);
              } catch (_) {}
            }
          }
        }
        await loadSessions();
      }

      _isLoading = false;
      notifyListeners();
      return true;
    } on OtpException catch (e) {
      _failedOtpAttempts++;
      _errorMessage = e.message;
      _isLoading = false;
      notifyListeners();
      return false;
    } on NetworkAuthException catch (e) {
      _errorMessage = e.message;
      _isLoading = false;
      notifyListeners();
      return false;
    } catch (e) {
      _isLoading = false;
      _errorMessage = e.toString().replaceAll('Exception: ', '');
      notifyListeners();
      return false;
    }
  }

  /// Gửi mã OTP khôi phục mật khẩu tới Email hoặc SĐT người dùng nhập
  Future<bool> requestForgotPasswordOtp(String identifier) async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      await _authRepository.requestForgotPasswordOtp(identifier);
      _isLoading = false;
      _startOtpTimer();
      notifyListeners();
      return true;
    } on NetworkAuthException catch (e) {
      _errorMessage = e.message;
      _isLoading = false;
      notifyListeners();
      return false;
    } catch (e) {
      _errorMessage = e.toString().replaceAll('Exception: ', '');
      _isLoading = false;
      notifyListeners();
      return false;
    }
  }

  /// Gửi lại mã OTP
  Future<void> resendOtp() async {
    if (!canResendOtp) {
      if (_remainingResendAttempts <= 0) {
        _errorMessage = 'Bạn đã dùng hết số lần gửi lại OTP trong ngày.';
        notifyListeners();
      }
      return;
    }

    _isLoading = true;
    notifyListeners();

    try {
      await _authRepository.resendOtp();
      _remainingResendAttempts--;
      _startOtpTimer();
    } on NetworkAuthException catch (e) {
      _errorMessage = e.message;
    } catch (e) {
      _errorMessage = e.toString().replaceAll('Exception: ', '');
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  /// Cập nhật mật khẩu mới và thu hồi các phiên đăng nhập khác
  Future<bool> resetPassword(String newPassword) async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      await _authRepository.resetPassword(newPassword: newPassword);
      if (_currentUser != null) {
        try {
          _activeSessions = await _authRepository.getActiveSessions();
        } catch (_) {}
      }

      _isLoading = false;
      notifyListeners();
      return true;
    } on NetworkAuthException catch (e) {
      _isLoading = false;
      _errorMessage = e.message;
      notifyListeners();
      return false;
    } catch (e) {
      _isLoading = false;
      _errorMessage = 'Không thể đặt lại mật khẩu. Vui lòng thử lại.';
      notifyListeners();
      return false;
    }
  }

  /// Đổi mật khẩu chủ động
  Future<bool> changePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      await _authRepository.changePassword(
        currentPassword: currentPassword,
        newPassword: newPassword,
      );
      _activeSessions = await _authRepository.getActiveSessions();

      _isLoading = false;
      notifyListeners();
      return true;
    } on InvalidCredentialsException catch (e) {
      _isLoading = false;
      _errorMessage = e.message;
      notifyListeners();
      return false;
    } on NetworkAuthException catch (e) {
      _isLoading = false;
      _errorMessage = e.message;
      notifyListeners();
      return false;
    } catch (e) {
      _isLoading = false;
      _errorMessage = e.toString().replaceAll('Exception: ', '');
      notifyListeners();
      return false;
    }
  }

  /// Tải danh sách các phiên thiết bị đang hoạt động
  Future<void> loadSessions() async {
    try {
      _activeSessions = await _authRepository.getActiveSessions();
      notifyListeners();
    } catch (_) {}
  }

  /// Thu hồi một phiên làm việc cụ thể
  Future<void> revokeSession(String sessionId) async {
    _isLoading = true;
    notifyListeners();

    try {
      await _authRepository.revokeSession(sessionId);
      _activeSessions = await _authRepository.getActiveSessions();
    } catch (_) {
      _activeSessions = _activeSessions
          .where((s) => s.id != sessionId)
          .toList();
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  /// Đăng xuất tài khoản
  Future<void> logout() async {
    _currentUser = null;
    _activeSessions = [];
    _pendingFullName = null;
    _pendingEmail = null;
    _pendingPhone = null;
    _pendingFlow = null;
    _failedOtpAttempts = 0;
    _remainingResendAttempts = 3;
    _otpCountdown = 105;
    _cancelOtpTimer();
    _errorMessage = null;
    _lockUntil = null;
    notifyListeners();

    try {
      if (GetIt.I.isRegistered<ApiClient>()) {
        await PushNotificationService.instance.unregisterDeviceToken(
          GetIt.I<ApiClient>(),
        );
      }
      if (GetIt.I.isRegistered<RealtimeService>()) {
        GetIt.I<RealtimeService>().disconnect();
      }
      if (GetIt.I.isRegistered<LoanController>()) {
        GetIt.I<LoanController>().clear();
      }
      if (GetIt.I.isRegistered<CreditProfileController>()) {
        GetIt.I<CreditProfileController>().clear();
      }
      if (GetIt.I.isRegistered<CreditReportController>()) {
        GetIt.I<CreditReportController>().clear();
      }
      if (GetIt.I.isRegistered<DebtStrategyController>()) {
        GetIt.I<DebtStrategyController>().clear();
      }
      if (GetIt.I.isRegistered<PaymentScheduleController>()) {
        GetIt.I<PaymentScheduleController>().clear();
      }
      if (GetIt.I.isRegistered<SimulationController>()) {
        GetIt.I<SimulationController>().clear();
      }
    } catch (_) {}

    try {
      await _authRepository.logout();
    } catch (_) {}
  }

  // ================= Tiện ích Hỗ trợ Dev/QA =================
  void setDevState(DevAuthState state) {
    _cancelOtpTimer();
    _errorMessage = null;

    switch (state) {
      case DevAuthState.normal:
        _isLoading = false;
        _currentUser = null;
        _lockUntil = null;
        break;
      case DevAuthState.loading:
        _isLoading = true;
        break;
      case DevAuthState.invalidCredentials:
        _isLoading = false;
        _errorMessage =
            'Thông tin đăng nhập không hợp lệ. Vui lòng kiểm tra lại.';
        break;
      case DevAuthState.accountUnverified:
        _isLoading = false;
        _pendingFullName = 'Nguyễn Văn Dev';
        _pendingEmail = 'dev@test.com';
        _pendingPhone = '0900000001';
        _pendingFlow = OtpFlow.register;
        _startOtpTimer();
        break;
      case DevAuthState.accountLocked:
        _isLoading = false;
        _lockUntil = DateTime.now().add(const Duration(minutes: 15));
        _errorMessage = 'Tài khoản bị tạm khóa 15 phút do nhập sai nhiều lần.';
        break;
      case DevAuthState.networkError:
        _isLoading = false;
        _errorMessage = 'Mất kết nối mạng. Vui lòng kiểm tra kết nối Internet.';
        break;
      case DevAuthState.sessionExpired:
        _isLoading = false;
        _currentUser = null;
        _errorMessage = 'Phiên đăng nhập đã hết hạn. Vui lòng đăng nhập lại.';
        break;
    }
    notifyListeners();
  }

  /// Xuất báo cáo tóm tắt hồ sơ năng lực tài chính PDF
  Future<String?> exportFinancialProfilePdf() async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();
    try {
      final url = await _authRepository.exportFinancialProfilePdf();
      _isLoading = false;
      notifyListeners();
      return url;
    } catch (e) {
      _isLoading = false;
      _errorMessage = e.toString().replaceAll('Exception: ', '');
      notifyListeners();
      return null;
    }
  }

  /// Tải trực tiếp file PDF hồ sơ năng lực tài chính về thiết bị (không lưu R2)
  Future<List<int>?> downloadFinancialProfilePdfBytes() async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();
    try {
      final bytes = await _authRepository.downloadFinancialProfilePdfBytes();
      _isLoading = false;
      notifyListeners();
      return bytes;
    } catch (e) {
      _isLoading = false;
      _errorMessage = e.toString().replaceAll('Exception: ', '');
      notifyListeners();
      return null;
    }
  }

  /// Gửi hồ sơ xác thực định danh điện tử eKYC C06
  Future<bool> verifyEkyc({
    required String idCardNumber,
    required String frontCardUrl,
    required String backCardUrl,
    String? fullName,
    String? dateOfBirth,
    String? address,
  }) async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();
    try {
      final updated = await _authRepository.verifyEkyc(
        idCardNumber: idCardNumber,
        frontCardUrl: frontCardUrl,
        backCardUrl: backCardUrl,
        fullName: fullName,
        dateOfBirth: dateOfBirth,
        address: address,
      );
      _currentUser = updated;
      _isLoading = false;
      notifyListeners();
      return true;
    } catch (e) {
      _isLoading = false;
      _errorMessage = e.toString().replaceAll('Exception: ', '');
      notifyListeners();
      return false;
    }
  }

  // ================= Quản lý Timer OTP =================
  void _startOtpTimer() {
    _cancelOtpTimer();
    _otpCountdown = 105;
    _otpTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (_otpCountdown > 0) {
        _otpCountdown--;
        notifyListeners();
      } else {
        timer.cancel();
        notifyListeners();
      }
    });
  }

  void cancelOtpTimer() => _cancelOtpTimer();

  void _cancelOtpTimer() {
    _otpTimer?.cancel();
    _otpTimer = null;
  }

  @override
  void dispose() {
    _cancelOtpTimer();
    super.dispose();
  }
}
