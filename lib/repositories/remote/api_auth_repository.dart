import 'dart:async';
import 'dart:io';

import '../../core/network/api_client.dart';
import '../../models/auth_token_model.dart';
import '../../models/session_model.dart';
import '../../models/user_model.dart';
import '../../services/session_storage_service.dart';
import '../interfaces/auth_repository.dart';

/// Triển khai thực tế của AuthRepository gọi tới Backend API thông qua ApiClient
class ApiAuthRepository implements AuthRepository {
  final ApiClient client;
  final SessionStorageService sessionStorage;

  String? _pendingChallengeToken;
  String? _pendingIdentifier;
  String? _pendingResetToken;
  bool _pendingRememberMe = true;

  ApiAuthRepository({
    required this.client,
    SessionStorageService? sessionStorage,
  }) : sessionStorage = sessionStorage ?? SessionStorageService();

  /// Phương thức bọc cuộc gọi API để chuẩn hóa và chuyển đổi mã lỗi HTTP sang Custom Exceptions
  Future<T> _handleApiCall<T>(Future<dynamic> Function() request) async {
    try {
      final response = await request();
      return response as T;
    } on ApiException catch (e) {
      if (e.statusCode == 401) {
        throw const InvalidCredentialsException(
          'Thông tin đăng nhập không hợp lệ hoặc phiên đã hết hạn.',
        );
      }
      if (e.statusCode == 403) {
        final msg = e.message.toLowerCase();
        if (msg.contains('unverified') || msg.contains('chưa kích hoạt')) {
          throw const AccountUnverifiedException(
            '',
            message: 'Tài khoản chưa được kích hoạt qua OTP.',
          );
        }
        throw const AccountLockedException(
          'Tài khoản bị tạm khóa do vi phạm chính sách bảo mật.',
        );
      }
      if (e.statusCode == 429) {
        throw const OtpException(
          'Vượt quá giới hạn số lần yêu cầu hoặc nhập sai quá số lần quy định. Vui lòng chờ.',
          isExpired: false,
          remainingAttempts: 0,
        );
      }
      if (e.statusCode == 400 || e.statusCode == 422) {
        throw InvalidCredentialsException(e.message);
      }
      throw NetworkAuthException(e.message);
    } on SocketException catch (_) {
      throw const NetworkAuthException(
        'Mất kết nối mạng. Vui lòng kiểm tra Wifi/4G.',
      );
    } on TimeoutException catch (_) {
      throw const NetworkAuthException(
        'Yêu cầu đã quá thời gian phản hồi (Timeout). Vui lòng thử lại.',
      );
    } catch (e) {
      final errorString = e.toString().toLowerCase();

      if (errorString.contains('401')) {
        throw const InvalidCredentialsException(
          'Thông tin đăng nhập không hợp lệ hoặc phiên đã hết hạn.',
        );
      }
      if (errorString.contains('403')) {
        if (errorString.contains('unverified') ||
            errorString.contains('chưa kích hoạt')) {
          throw const AccountUnverifiedException(
            '',
            message: 'Tài khoản chưa được kích hoạt qua OTP.',
          );
        }
        throw const AccountLockedException(
          'Tài khoản bị tạm khóa do vi phạm chính sách bảo mật.',
        );
      }
      if (errorString.contains('429')) {
        throw const OtpException(
          'Vượt quá giới hạn số lần yêu cầu hoặc nhập sai quá số lần quy định. Vui lòng chờ.',
          isExpired: false,
          remainingAttempts: 0,
        );
      }
      if (errorString.contains('400') || errorString.contains('422')) {
        throw InvalidCredentialsException(
          e
              .toString()
              .replaceAll('Exception: ', '')
              .replaceAll('UnimplementedError: ', ''),
        );
      }
      if (errorString.contains('network') ||
          errorString.contains('connection') ||
          errorString.contains('socket')) {
        throw NetworkAuthException(e.toString());
      }

      rethrow;
    }
  }

  String _deviceName() =>
      'Android Device (${sessionStorage.getOrCreateDeviceId()})';

  DateTime? _parseExpiry(dynamic raw) {
    if (raw == null) return null;
    if (raw is DateTime) return raw;
    return DateTime.tryParse(raw.toString());
  }

  @override
  Future<AuthTokenModel?> checkSession() async {
    // 1. Nếu ApiClient chưa có token trong RAM, khôi phục từ SessionStorageService
    final savedToken = sessionStorage.getSavedTokenSync();
    if (client.authToken == null || client.authToken!.isEmpty) {
      if (savedToken != null && !savedToken.isExpired) {
        client.setAuthToken(savedToken.accessToken);
      } else {
        return null;
      }
    }

    try {
      final refreshHeader = savedToken?.refreshToken;
      final response = await _handleApiCall<dynamic>(
        () => client.get(
          '/api/auth/session',
          headers: (refreshHeader != null && refreshHeader.isNotEmpty)
              ? {'x-refresh-token': refreshHeader}
              : null,
        ),
      );
      if (response == null) return null;
      final data = response is Map<String, dynamic>
          ? (response['data'] ?? response)
          : response;
      final parsed = AuthTokenModel.fromJson(
        Map<String, dynamic>.from(data as Map),
      );
      final currentSaved = await sessionStorage.getSavedToken();
      final session = AuthTokenModel(
        accessToken: parsed.accessToken.isNotEmpty
            ? parsed.accessToken
            : client.authToken ?? '',
        refreshToken:
            (parsed.refreshToken != null && parsed.refreshToken!.isNotEmpty)
            ? parsed.refreshToken
            : currentSaved?.refreshToken,
        expiresAt:
            currentSaved?.expiresAt ??
            DateTime.now().add(const Duration(days: 30)),
        accessExpiresAt: parsed.expiresAt ?? currentSaved?.accessExpiresAt,
        userId: parsed.userId ?? currentSaved?.userId,
      );
      if (session.accessToken.isNotEmpty) {
        client.setAuthToken(session.accessToken);
        await sessionStorage.saveSession(token: session);
      }
      return session;
    } catch (e) {
      if (e is InvalidCredentialsException) {
        await sessionStorage.clearSession();
        client.clearAuthToken();
        return null;
      }
      // Khi mất mạng tạm thời nhưng token còn hạn, duy trì phiên đã lưu
      final fallbackToken = await sessionStorage.getSavedToken();
      if (fallbackToken != null && !fallbackToken.isExpired) {
        return fallbackToken;
      }
      return null;
    }
  }

  @override
  Future<UserModel> login({
    required String identifier,
    required String password,
    bool rememberMe = true,
  }) async {
    _pendingRememberMe = rememberMe;

    final response = await _handleApiCall<dynamic>(
      () => client.post(
        '/api/auth/login',
        headers: {
          'x-device-name': _deviceName(),
          'x-platform': 'Flutter - Android',
        },
        body: {
          'identifier': identifier.trim(),
          'password': password,
          'remember_me': rememberMe,
        },
      ),
    );

    final raw = response is Map<String, dynamic>
        ? response
        : <String, dynamic>{};
    final data = raw['data'] is Map<String, dynamic>
        ? raw['data'] as Map<String, dynamic>
        : raw;

    if (data['requires_otp'] == true ||
        data['otp_required'] == true ||
        raw['requires_otp'] == true) {
      final challenge = data['challenge_token'] ?? raw['challenge_token'];
      _pendingChallengeToken = challenge?.toString();
      final email = (data['email'] ?? raw['email'] ?? identifier.trim())
          .toString();
      _pendingIdentifier = email;
      final phone = (data['phone'] ?? raw['phone'])?.toString();
      throw NewDeviceOtpRequiredException(email, phone: phone);
    }

    // Trích xuất Token xác thực và lưu vào ApiClient
    final token =
        data['token'] ??
        data['accessToken'] ??
        data['access_token'] ??
        raw['token'] ??
        raw['accessToken'];
    if (token != null && token.toString().isNotEmpty) {
      client.setAuthToken(token.toString());
    }

    final userMap = data['user'] is Map<String, dynamic>
        ? Map<String, dynamic>.from(data['user'] as Map)
        : Map<String, dynamic>.from(data);

    if (token != null && userMap['token'] == null) {
      userMap['token'] = token.toString();
    }

    final user = UserModel.fromJson(userMap);

    // Lưu phiên làm việc bền vững xuống SessionStorageService (chỉ khi bật Ghi nhớ)
    if (token != null && token.toString().isNotEmpty) {
      final tokenModel = AuthTokenModel(
        accessToken: token.toString(),
        refreshToken: (data['refreshToken'] ?? data['refresh_token'] ?? '')
            .toString(),
        expiresAt: DateTime.now().add(Duration(days: rememberMe ? 30 : 1)),
        accessExpiresAt: _parseExpiry(data['expires_at'] ?? raw['expires_at']),
        userId: user.userId,
      );
      if (rememberMe) {
        await sessionStorage.saveSession(
          token: tokenModel,
          user: user,
          identifier: identifier,
        );
      } else {
        await sessionStorage.clearSession(keepMemoryCache: true);
      }
    } else {
      if (!rememberMe) {
        await sessionStorage.clearSession(keepMemoryCache: true);
      }
    }

    return user;
  }

  @override
  Future<void> register(Map<String, dynamic> registerData) async {
    _pendingIdentifier = registerData['email']?.toString();
    _pendingChallengeToken = null;
    final response = await _handleApiCall<dynamic>(
      () => client.post('/api/auth/register', body: registerData),
    );
    if (response is Map<String, dynamic>) {
      final data = response['data'] is Map<String, dynamic>
          ? response['data'] as Map<String, dynamic>
          : response;
      final token = data['challenge_token'] ?? response['challenge_token'];
      if (token != null && token.toString().isNotEmpty) {
        _pendingChallengeToken = token.toString();
      }
    }
  }

  @override
  Future<bool> verifyOtp({
    required String otp,
    required String flowType,
  }) async {
    final response = await _handleApiCall<dynamic>(
      () => client.post(
        '/api/auth/verify-otp',
        headers: {
          'x-device-name': _deviceName(),
          'x-platform': 'Flutter - Android',
        },
        body: {
          'otp': otp,
          'flow_type': flowType,
          if (_pendingChallengeToken != null)
            'challenge_token': _pendingChallengeToken,
          if (_pendingIdentifier != null) 'identifier': _pendingIdentifier,
        },
      ),
    );

    if (response is Map<String, dynamic>) {
      final data = response['data'] is Map<String, dynamic>
          ? response['data'] as Map<String, dynamic>
          : response;
      final resetToken = data['reset_token'] ?? response['reset_token'];
      if (resetToken != null && resetToken.toString().isNotEmpty) {
        _pendingResetToken = resetToken.toString();
      }

      // Khi xác thực OTP đăng ký thành công, Backend cấp ngay accessToken + refreshToken + user
      final token =
          data['token'] ??
          data['accessToken'] ??
          data['access_token'] ??
          response['token'] ??
          response['accessToken'];
      if (token != null && token.toString().isNotEmpty) {
        final accessTokenStr = token.toString();
        client.setAuthToken(accessTokenStr);

        final userMap = data['user'] is Map<String, dynamic>
            ? Map<String, dynamic>.from(data['user'] as Map)
            : null;
        final user = userMap != null
            ? UserModel.fromJson({...userMap, 'token': accessTokenStr})
            : null;

        final refreshTokenStr =
            (data['refreshToken'] ?? data['refresh_token'] ?? '').toString();
        final tokenModel = AuthTokenModel(
          accessToken: accessTokenStr,
          refreshToken: refreshTokenStr,
          expiresAt: DateTime.now().add(
            Duration(days: _pendingRememberMe ? 30 : 1),
          ),
          accessExpiresAt: _parseExpiry(
            data['expires_at'] ?? response['expires_at'],
          ),
          userId: user?.userId ?? 0,
        );
        if (flowType == 'LOGIN_DEVICE' && !_pendingRememberMe) {
          await sessionStorage.clearSession(keepMemoryCache: true);
        } else {
          await sessionStorage.saveSession(
            token: tokenModel,
            user: user,
            identifier: user?.email ?? _pendingIdentifier,
          );
        }
      }

      return (response['success'] ?? true) as bool;
    }
    return true;
  }

  @override
  Future<void> requestForgotPasswordOtp(String identifier) async {
    _pendingIdentifier = identifier.trim();
    final response = await _handleApiCall<dynamic>(
      () => client.post(
        '/api/auth/resend-otp',
        body: {'identifier': _pendingIdentifier, 'flow_type': 'RESET_PASSWORD'},
      ),
    );
    if (response is Map<String, dynamic>) {
      final data = response['data'] is Map<String, dynamic>
          ? response['data'] as Map<String, dynamic>
          : response;
      final token = data['challenge_token'] ?? response['challenge_token'];
      if (token != null && token.toString().isNotEmpty) {
        _pendingChallengeToken = token.toString();
      }
    }
  }

  @override
  Future<void> resendOtp() async {
    final response = await _handleApiCall<dynamic>(
      () => client.post(
        '/api/auth/resend-otp',
        body: {
          if (_pendingChallengeToken != null)
            'challenge_token': _pendingChallengeToken,
          if (_pendingIdentifier != null) 'identifier': _pendingIdentifier,
        },
      ),
    );
    if (response is Map<String, dynamic>) {
      final data = response['data'] is Map<String, dynamic>
          ? response['data'] as Map<String, dynamic>
          : response;
      final token = data['challenge_token'] ?? response['challenge_token'];
      if (token != null && token.toString().isNotEmpty) {
        _pendingChallengeToken = token.toString();
      }
    }
  }

  @override
  Future<void> resetPassword({required String newPassword}) async {
    await _handleApiCall<dynamic>(
      () => client.post(
        '/api/auth/reset-password',
        body: {
          'new_password': newPassword,
          if (_pendingResetToken != null) 'reset_token': _pendingResetToken,
        },
      ),
    );
    _pendingResetToken = null;
    _pendingChallengeToken = null;
  }

  @override
  Future<void> changePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    await _handleApiCall<dynamic>(
      () => client.post(
        '/api/auth/change-password',
        body: {
          'current_password': currentPassword,
          'new_password': newPassword,
        },
      ),
    );
  }

  @override
  Future<List<SessionModel>> getActiveSessions() async {
    final response = await _handleApiCall<dynamic>(
      () => client.get('/api/auth/sessions'),
    );

    final List<dynamic> list = response is List
        ? response
        : (response is Map<String, dynamic>
              ? (response['data'] as List? ?? [])
              : []);

    return list
        .map(
          (item) =>
              SessionModel.fromJson(Map<String, dynamic>.from(item as Map)),
        )
        .toList();
  }

  @override
  Future<void> revokeSession(String sessionId) async {
    await _handleApiCall<dynamic>(
      () => client.delete('/api/auth/sessions/$sessionId'),
    );
  }

  @override
  Future<UserModel> getProfile() async {
    final response = await _handleApiCall<dynamic>(
      () => client.get('/api/user/profile'),
    );
    final raw = response is Map<String, dynamic>
        ? response
        : <String, dynamic>{};
    final data = raw['data'] is Map<String, dynamic>
        ? raw['data'] as Map<String, dynamic>
        : raw;
    return UserModel.fromJson(Map<String, dynamic>.from(data as Map));
  }

  @override
  Future<UserModel> updateProfile(Map<String, dynamic> profileData) async {
    final response = await _handleApiCall<dynamic>(
      () => client.put('/api/user/profile', body: profileData),
    );
    final raw = response is Map<String, dynamic>
        ? response
        : <String, dynamic>{};
    final data = raw['data'] is Map<String, dynamic>
        ? raw['data'] as Map<String, dynamic>
        : raw;
    return UserModel.fromJson(Map<String, dynamic>.from(data as Map));
  }

  @override
  Future<UserModel> updateSecuritySettings({
    bool? isBiometricEnabled,
    bool? isAutoLockEnabled,
  }) async {
    final body = <String, dynamic>{};
    if (isBiometricEnabled != null) {
      body['is_biometric_enabled'] = isBiometricEnabled;
    }
    if (isAutoLockEnabled != null) {
      body['auto_lock_enabled'] = isAutoLockEnabled;
    }
    final response = await _handleApiCall<dynamic>(
      () => client.put('/api/user/security-settings', body: body),
    );
    final raw = response is Map<String, dynamic>
        ? response
        : <String, dynamic>{};
    final data = raw['data'] is Map<String, dynamic>
        ? raw['data'] as Map<String, dynamic>
        : raw;
    return UserModel.fromJson(Map<String, dynamic>.from(data as Map));
  }

  @override
  Future<String> exportFinancialProfilePdf() async {
    final response = await _handleApiCall<dynamic>(
      () => client.get('/api/user/financial-profile-pdf'),
    );
    final raw = response is Map<String, dynamic>
        ? response
        : <String, dynamic>{};
    final data = raw['data'] is Map<String, dynamic>
        ? raw['data'] as Map<String, dynamic>
        : raw;
    return (data['pdf_url'] ?? data['url'] ?? data['view_url'] ?? '')
        .toString();
  }

  @override
  Future<List<int>> downloadFinancialProfilePdfBytes() async {
    return await _handleApiCall<List<int>>(
      () => client.getBytes('/api/user/financial-profile-pdf?direct=1'),
    );
  }

  @override
  Future<UserModel> verifyEkyc({
    required String idCardNumber,
    required String frontCardUrl,
    required String backCardUrl,
    String? fullName,
    String? dateOfBirth,
    String? address,
  }) async {
    final response = await _handleApiCall<dynamic>(
      () => client.post(
        '/api/user/ekyc-verify',
        body: {
          if (idCardNumber.trim().isNotEmpty) 'id_card_number': idCardNumber,
          'front_card_url': frontCardUrl,
          'back_card_url': backCardUrl,
          if (fullName != null && fullName.trim().isNotEmpty)
            'full_name': fullName.trim(),
          if (dateOfBirth != null && dateOfBirth.trim().isNotEmpty)
            'date_of_birth': dateOfBirth.trim(),
          if (address != null && address.trim().isNotEmpty)
            'address': address.trim(),
        },
      ),
    );
    final raw = response is Map<String, dynamic>
        ? response
        : <String, dynamic>{};
    final data = raw['data'] is Map<String, dynamic>
        ? raw['data'] as Map<String, dynamic>
        : raw;
    final updated = UserModel.fromJson(Map<String, dynamic>.from(data as Map));
    await sessionStorage.saveSession(user: updated);
    return updated;
  }

  @override
  Future<void> registerBiometric({
    required String deviceId,
    required String publicKey,
  }) async {
    await _handleApiCall<dynamic>(
      () => client.post(
        '/api/auth/biometric/register',
        body: {'device_id': deviceId, 'public_key': publicKey},
      ),
    );
  }

  @override
  Future<String> requestBiometricChallenge({required String deviceId}) async {
    final response = await _handleApiCall<dynamic>(
      () => client.post(
        '/api/auth/biometric/challenge',
        body: {'device_id': deviceId},
      ),
    );
    final raw = response is Map<String, dynamic>
        ? response
        : <String, dynamic>{};
    final data = raw['data'] is Map<String, dynamic>
        ? raw['data'] as Map<String, dynamic>
        : raw;
    final challenge = (data['challenge'] ?? raw['challenge'] ?? '').toString();
    if (challenge.isEmpty) {
      throw const InvalidCredentialsException(
        'Không nhận được thử thách sinh trắc học từ máy chủ.',
      );
    }
    return challenge;
  }

  @override
  Future<UserModel> verifyBiometricLogin({
    required String deviceId,
    required String challenge,
    required String signature,
    bool rememberMe = true,
  }) async {
    _pendingRememberMe = rememberMe;
    final response = await _handleApiCall<dynamic>(
      () => client.post(
        '/api/auth/biometric/verify',
        headers: {
          'x-device-name': _deviceName(),
          'x-platform': 'Flutter - Android',
        },
        body: {
          'device_id': deviceId,
          'challenge': challenge,
          'signature': signature,
          'remember_me': rememberMe,
        },
      ),
    );
    final raw = response is Map<String, dynamic>
        ? response
        : <String, dynamic>{};
    final data = raw['data'] is Map<String, dynamic>
        ? raw['data'] as Map<String, dynamic>
        : raw;

    final token =
        data['token'] ??
        data['accessToken'] ??
        data['access_token'] ??
        raw['token'] ??
        raw['accessToken'];
    if (token != null && token.toString().isNotEmpty) {
      client.setAuthToken(token.toString());
    }

    final userMap = data['user'] is Map<String, dynamic>
        ? Map<String, dynamic>.from(data['user'] as Map)
        : Map<String, dynamic>.from(data);
    if (token != null && userMap['token'] == null) {
      userMap['token'] = token.toString();
    }
    final user = UserModel.fromJson(userMap);

    if (token != null && token.toString().isNotEmpty) {
      final tokenModel = AuthTokenModel(
        accessToken: token.toString(),
        refreshToken: (data['refreshToken'] ?? data['refresh_token'] ?? '')
            .toString(),
        expiresAt: DateTime.now().add(Duration(days: rememberMe ? 30 : 1)),
        accessExpiresAt: _parseExpiry(data['expires_at'] ?? raw['expires_at']),
        userId: user.userId,
      );
      if (rememberMe) {
        await sessionStorage.saveSession(
          token: tokenModel,
          user: user,
          identifier: user.email,
        );
      } else {
        await sessionStorage.clearSession(keepMemoryCache: true);
      }
    }
    return user;
  }

  @override
  Future<void> revokeBiometric({String? deviceId}) async {
    await _handleApiCall<dynamic>(
      () => client.delete(
        deviceId != null && deviceId.trim().isNotEmpty
            ? '/api/auth/biometric?device_id=${Uri.encodeQueryComponent(deviceId.trim())}'
            : '/api/auth/biometric',
      ),
    );
  }

  @override
  Future<void> logout() async {
    try {
      await _handleApiCall<dynamic>(() => client.post('/api/auth/logout'));
    } finally {
      client.clearAuthToken();
      await sessionStorage.clearSession();
    }
  }
}
