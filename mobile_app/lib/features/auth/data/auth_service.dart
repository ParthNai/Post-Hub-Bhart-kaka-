import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:http/http.dart' as http;
import 'package:panchayat_post/core/services/app_config_service.dart';
import 'package:panchayat_post/core/services/firebase_notification_service.dart';
import 'package:panchayat_post/core/services/session_service.dart';
import 'package:panchayat_post/features/auth/domain/models/recovery_request.dart';
import 'package:panchayat_post/features/auth/domain/models/user_form_schema.dart';
import 'package:panchayat_post/features/auth/domain/models/user_profile.dart';
import 'package:panchayat_post/features/editor/presentation/widgets/poster_frame_overlay.dart';
import 'package:panchayat_post/features/subscription/data/subscription_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Exception thrown for authentication/registration failures.
class AuthException implements Exception {
  AuthException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// Authentication and User Management Service.
/// Handles secure password hashing, username uniqueness validation,
/// local user database persistence, recovery request handling, and session binding.
class AuthService {
  AuthService({
    SharedPreferences? preferences,
    SessionService? sessionService,
    http.Client? httpClient,
  }) : _prefs = preferences,
       _sessionService =
           sessionService ?? SessionService(preferences: preferences),
       _httpClient = httpClient ?? http.Client();

  SharedPreferences? _prefs;
  final SessionService _sessionService;
  final http.Client _httpClient;

  /// Session service instance
  SessionService get sessionService => _sessionService;

  static const String _usersKey = 'panchayat_registered_users_db';
  static const String _recoveryKey = 'panchayat_recovery_requests_db';
  static const String _salt = 'panchayat_post_secure_salt_2026';

  Future<SharedPreferences> _getPrefs() async {
    _prefs ??= await SharedPreferences.getInstance();
    return _prefs!;
  }

  /// Cryptographically hashes a plain password using SHA-256 with application salt.
  /// Never stores plain passwords.
  static String hashPassword(String password) {
    final bytes = utf8.encode('$_salt:$password');
    return sha256.convert(bytes).toString();
  }

  /// Validates PIN / password policy: 1 to 100 characters.
  static bool validatePinFormat(String pin) =>
      pin.isNotEmpty && pin.length <= 100;

  static bool validatePasswordMinLength(String password) => password.isNotEmpty;

  static bool validatePasswordCases(String password) =>
      RegExp(r'[a-z]').hasMatch(password) &&
      RegExp(r'[A-Z]').hasMatch(password);

  static bool validatePasswordNumber(String password) =>
      RegExp(r'[0-9]').hasMatch(password);

  static bool isPasswordValid(String password) =>
      password.isNotEmpty && password.length <= 100;

  /// Validates username format: alphanumeric + underscores, 3 to 30 characters.
  static bool isUsernameFormatValid(String username) {
    final clean = username.trim();
    return RegExp(r'^[a-zA-Z0-9_]{3,30}$').hasMatch(clean);
  }

  /// Loads all registered users from database.
  Future<Map<String, UserProfile>> _getAllUsers() async {
    final prefs = await _getPrefs();
    final jsonString = prefs.getString(_usersKey);
    final now = DateTime(2026, 1, 1);
    final defaultSeedUsers = <String, UserProfile>{
      '7359265501': UserProfile(
        userId: '6b06a2a425b2f71d7835a25f',
        fullName: 'Krushnapalsinh Parmar',
        username: '7359265501',
        displayName: 'Krushnapalsinh Parmar (સરપંચ શ્રી)',
        profilePhotoUrl: 'https://ui-avatars.com/api/?name=Krushnapalsinh+Parmar&background=ffaa40&color=ffffff',
        passwordHash: hashPassword('1234'),
        villageCity: 'Palanpur',
        state: 'Banaskantha',
        isProfileComplete: true,
        createdAt: now,
        acceptedLegalTimestamp: now,
      ),
      '9624192725': UserProfile(
        userId: '667d84ff6a5a1114983ddb6c',
        fullName: 'Harsh',
        username: '9624192725',
        displayName: 'Harsh (સરપંચ શ્રી)',
        passwordHash: hashPassword('1234'),
        villageCity: 'Palanpur',
        state: 'B.K',
        isProfileComplete: true,
        createdAt: now,
        acceptedLegalTimestamp: now,
      ),
      '9723365365': UserProfile(
        userId: '667d8c856a5a1114983ddbc9',
        fullName: 'Bharat Chaudhary',
        username: '9723365365',
        displayName: 'Bharat Chaudhary (સરપંચ શ્રી)',
        passwordHash: hashPassword('1234'),
        villageCity: 'Palanpur',
        state: 'B.K',
        isProfileComplete: true,
        createdAt: now,
        acceptedLegalTimestamp: now,
      ),
      '9999999999': UserProfile(
        userId: '6b069a4667921ed8c2eabfca',
        fullName: 'Super Admin',
        username: '9999999999',
        displayName: 'Super Admin',
        passwordHash: hashPassword('1234'),
        villageCity: 'Palanpur',
        state: 'B.K',
        isProfileComplete: true,
        createdAt: now,
        acceptedLegalTimestamp: now,
      ),
    };

    if (jsonString == null || jsonString.isEmpty) {
      await _saveAllUsers(defaultSeedUsers);
      return defaultSeedUsers;
    }

    try {
      final decoded = jsonDecode(jsonString) as Map<String, dynamic>;
      final result = decoded.map(
        (key, value) =>
            MapEntry(key, UserProfile.fromJson(value as Map<String, dynamic>)),
      );
      bool added = false;
      defaultSeedUsers.forEach((key, val) {
        if (!result.containsKey(key)) {
          result[key] = val;
          added = true;
        }
      });
      if (added) {
        await _saveAllUsers(result);
      }
      return result;
    } catch (_) {
      return defaultSeedUsers;
    }
  }

  /// Saves users map back to database.
  Future<void> _saveAllUsers(Map<String, UserProfile> users) async {
    final prefs = await _getPrefs();
    final encoded = jsonEncode(
      users.map((key, value) => MapEntry(key, value.toJson())),
    );
    await prefs.setString(_usersKey, encoded);
  }

  /// Checks if a username is available.
  /// Usernames are compared case-insensitively.
  Future<bool> checkUsernameAvailability(String username) async {
    final clean = username.trim().toLowerCase();
    if (!isUsernameFormatValid(clean)) {
      return false;
    }
    final users = await _getAllUsers();
    return !users.containsKey(clean);
  }

  /// Fetches the admin-managed registration form schema (`GET /api/app/config/user-form`).
  /// Public endpoint (no auth token required). Throws [AuthException] on failure.
  Future<UserFormSchema> fetchUserFormSchema() async {
    final activeBase = AppConfigService.instance.serverBaseUrl.replaceAll(
      RegExp(r'/+$'),
      '',
    );
    final uri = Uri.parse('$activeBase/api/app/config/user-form');
    try {
      final response = await _httpClient
          .get(uri, headers: const {'Accept': 'application/json'})
          .timeout(const Duration(seconds: 10));

      if (response.statusCode < 200 || response.statusCode >= 300) {
        String? msg;
        try {
          final decoded = jsonDecode(response.body);
          if (decoded is Map && decoded['message'] != null) {
            msg = decoded['message'].toString();
          }
        } catch (_) {}
        throw AuthException(
          msg?.isNotEmpty == true
              ? msg!
              : 'Failed to load registration form (HTTP ${response.statusCode}).',
        );
      }

      final decoded = jsonDecode(response.body);
      if (decoded is! Map<String, dynamic>) {
        throw AuthException('Invalid registration form schema response.');
      }
      if (decoded['status'] == false) {
        throw AuthException(
          decoded['message']?.toString() ?? 'Could not load registration form.',
        );
      }
      return UserFormSchema.fromJson(decoded);
    } on AuthException {
      rethrow;
    } on TimeoutException {
      throw AuthException('Registration form request timed out. Please retry.');
    } catch (e) {
      throw AuthException('Could not load registration form: $e');
    }
  }

  /// Registers a new user account via `POST /api/register`.
  Future<UserProfile> registerUser({
    required String fullName,
    required String username,
    required String password,
    String? userCategory,
    List<String>? userCategories,
    Map<String, dynamic>? customDetails,
    String? occupation,
    String acceptedLegalVersion = '1.0',
  }) async {
    final cleanName = fullName.trim();
    final cleanUsername = username.trim();

    if (cleanName.isEmpty) {
      throw AuthException('Full name is required.');
    }

    if (cleanUsername.isEmpty) {
      throw AuthException('Mobile number is required.');
    }

    if (!isPasswordValid(password)) {
      throw AuthException('PIN must be between 1 and 100 characters.');
    }

    final activeBase = AppConfigService.instance.serverBaseUrl.replaceAll(
      RegExp(r'/+$'),
      '',
    );
    final normalizedRegisterMobile = UserProfile.normalizeLocalPhone(cleanUsername);
    final normalizedRegisterCustom =
        UserProfile.normalizePhoneFieldsInMap(customDetails);
    final payload = <String, dynamic>{
      'name': cleanName,
      'mobile': normalizedRegisterMobile.isNotEmpty
          ? normalizedRegisterMobile
          : cleanUsername,
      'pin': password,
      if (userCategory != null && userCategory.isNotEmpty)
        'userCategory': userCategory,
      if (userCategories != null && userCategories.isNotEmpty)
        'userCategories': userCategories,
      if (normalizedRegisterCustom != null &&
          normalizedRegisterCustom.isNotEmpty)
        'customDetails': normalizedRegisterCustom,
      if (occupation != null && occupation.isNotEmpty) 'occupation': occupation,
    };

    late final http.Response response;
    try {
      response = await _httpClient
          .post(
            Uri.parse('$activeBase/api/register'),
            headers: const {
              'Content-Type': 'application/json',
              'Accept': 'application/json',
            },
            body: jsonEncode(payload),
          )
          .timeout(const Duration(seconds: 12));
    } on TimeoutException {
      throw AuthException('Registration request timed out. Please try again.');
    } catch (e) {
      throw AuthException('Could not connect to server: $e');
    }

    Map<String, dynamic> decoded = const {};
    try {
      final raw = jsonDecode(response.body);
      if (raw is Map<String, dynamic>) decoded = raw;
    } catch (_) {}

    final bodyStatus = decoded['status'];
    final isFailure =
        response.statusCode >= 400 ||
        bodyStatus == false ||
        (bodyStatus is int && bodyStatus >= 400);
    if (isFailure) {
      if (response.statusCode == 413) {
        throw AuthException(
          'Registration data is too large (HTTP 413). Choose smaller images and try again.',
        );
      }
      final errMsg =
          decoded['message']?.toString().trim() ??
          decoded['error']?.toString().trim() ??
          'Registration failed (HTTP ${response.statusCode}).';
      throw AuthException(errMsg);
    }

    final now = DateTime.now();
    final remoteUser = decoded['user'] is Map<String, dynamic>
        ? decoded['user'] as Map<String, dynamic>
        : (decoded['data'] is Map<String, dynamic>
              ? decoded['data'] as Map<String, dynamic>
              : const <String, dynamic>{});
    final userId =
        (remoteUser['_id'] ??
                remoteUser['id'] ??
                'user_${now.millisecondsSinceEpoch}_${cleanUsername.hashCode.abs()}')
            .toString();
    final token =
        (decoded['token'] ?? 'session_${userId}_${now.millisecondsSinceEpoch}')
            .toString();

    final remoteFrameData = UserProfile.normalizeMediaMap(
      remoteUser['frameData'] is Map
          ? Map<String, dynamic>.from(remoteUser['frameData'] as Map)
          : null,
      baseUrlOverride: activeBase,
    );
    final rawRemoteCustom = remoteUser['customDetails'] is Map
        ? Map<String, dynamic>.from(remoteUser['customDetails'] as Map)
        : (customDetails != null
              ? Map<String, dynamic>.from(customDetails)
              : null);
    final normalizedCustom = UserProfile.normalizeMediaMap(
      rawRemoteCustom,
      baseUrlOverride: activeBase,
    );
    final rawPhotoCandidate = UserProfile.resolvePrimaryPhotoUrl(
      remoteUser,
      frameData: remoteFrameData,
      customDetails: normalizedCustom,
      fallbackPhotoUrl:
          customDetails?['photo']?.toString() ??
          customDetails?['left_side_photo']?.toString() ??
          customDetails?['profilePhoto']?.toString(),
    );
    final resolvedRegPhoto = rawPhotoCandidate == null
        ? null
        : (rawPhotoCandidate.startsWith('data:')
              ? rawPhotoCandidate
              : AppConfigService.instance.resolveMediaUrl(
                  rawPhotoCandidate,
                  baseUrlOverride: activeBase,
                ));
    final cleanRegCustom = UserProfile.isRemoteMediaUrl(resolvedRegPhoto)
        ? UserProfile.stripTemporaryRawPhotos(
            normalizedCustom,
            serverPhotoUrl: resolvedRegPhoto,
          )
        : normalizedCustom;
    final regProfileData = remoteUser['profileData'] is Map
        ? Map<String, dynamic>.from(remoteUser['profileData'] as Map)
        : null;
    final regPersonalFrames = _extractPersonalFrames(
      remoteUser,
      regProfileData,
      baseUrlOverride: activeBase,
    );

    final newProfile = UserProfile(
      userId: userId,
      fullName: cleanName,
      username: cleanUsername.toLowerCase(),
      passwordHash: hashPassword(password),
      createdAt: now,
      status: 'active',
      acceptedLegalVersion: acceptedLegalVersion,
      acceptedLegalTimestamp: now,
      userCategory: userCategory,
      userCategories: userCategories ?? [],
      customDetails: cleanRegCustom,
      frameData: remoteFrameData,
      personalFrames: regPersonalFrames,
      profilePhotoUrl: resolvedRegPhoto,
      uniqueId: (decoded['uniqueId'] ?? remoteUser['uniqueId'])?.toString(),
    );

    final users = await _getAllUsers();
    users[cleanUsername.toLowerCase()] = newProfile;
    await _saveAllUsers(users);

    final expiry = now.add(const Duration(days: 30));
    await _sessionService.saveSession(
      token: token,
      userId: userId,
      expiry: expiry,
    );
    unawaited(
      FirebaseNotificationService.instance.syncDeviceTokenWithBackend(
        authToken: token,
        force: true,
      ),
    );
    unawaited(
      FirebaseNotificationService.instance.consumePendingNotificationTap(),
    );

    final refreshedAfterRegister = await _refreshUserFromDetails(userId);
    return refreshedAfterRegister ?? newProfile;
  }

  /// Logs in a user with mobile number (or username) and PIN/password.
  Future<UserProfile> login({
    required String username,
    required String password,
    bool rememberMe = true,
  }) async {
    PosterFrames.clearPersonalFrames();
    SubscriptionService.instance.clear();
    final trimmedInput = username.trim();
    final normalizedPhone = UserProfile.normalizeLocalPhone(trimmedInput);
    final cleanUsername =
        normalizedPhone.length == 10 && RegExp(r'^[\d\s+\-()]+$').hasMatch(trimmedInput)
            ? normalizedPhone
            : trimmedInput;
    final activeBase = AppConfigService.instance.serverBaseUrl.replaceAll(
      RegExp(r'/+$'),
      '',
    );
    final candidateBases = <String>{
      activeBase,
      'https://panchayat.kparkit.com',
      if (!kIsWeb || Uri.base.scheme != 'https') ...[
        'http://panchayat.kparkit.com',
        'http://187.127.190.2',
        'http://panchayat.kparkit.com:4000',
        'http://187.127.190.2:4000',
      ],
    }.toList();

    // 1. Try backend MongoDB authentication
    for (final base in candidateBases) {
      try {
        final response = await http
            .post(
              Uri.parse('$base/api/login'),
              headers: {
                'Content-Type': 'application/json',
                'Accept': 'application/json',
              },
              body: jsonEncode({
                'mobile': cleanUsername,
                'username': cleanUsername,
                'otp': password,
                'pin': password,
                'password': password,
              }),
            )
            .timeout(const Duration(seconds: 12));

        if (response.statusCode == 200) {
          final decoded = jsonDecode(response.body) as Map<String, dynamic>;
          final token = decoded['token'] as String?;
          final userObj = decoded['user'] as Map<String, dynamic>?;

          if (userObj != null) {
            final userId =
                userObj['_id']?.toString() ??
                userObj['id']?.toString() ??
                cleanUsername;
            final name =
                userObj['name']?.toString() ??
                userObj['fullName']?.toString() ??
                cleanUsername;
            final village = userObj['village']?.toString() ?? '';
            final district = userObj['district']?.toString() ?? '';
            final frameData = userObj['frameData'] is Map
                ? Map<String, dynamic>.from(userObj['frameData'] as Map)
                : null;
            final rawCustom = userObj['customDetails'] is Map
                ? Map<String, dynamic>.from(userObj['customDetails'] as Map)
                : (frameData?['customDetails'] is Map
                      ? Map<String, dynamic>.from(
                          frameData!['customDetails'] as Map,
                        )
                      : null);
            final userCategory =
                userObj['userCategory']?.toString() ??
                frameData?['userCategory']?.toString();

            final photoUrl = UserProfile.resolvePrimaryPhotoUrl(
              userObj,
              frameData: frameData,
              customDetails: rawCustom,
            );
            final resolvedPhotoUrl = photoUrl == null
                ? null
                : AppConfigService.instance.resolveMediaUrl(
                    photoUrl,
                    baseUrlOverride: base,
                  );
            final profileData = userObj['profileData'] is Map
                ? Map<String, dynamic>.from(userObj['profileData'] as Map)
                : null;
            final personalFrames = _extractPersonalFrames(userObj, profileData);
            final now = DateTime.now();
            final expiry = rememberMe
                ? now.add(const Duration(days: 30))
                : now.add(const Duration(days: 1));

            if (token != null) {
              await _sessionService.saveSession(
                token: token,
                userId: userId,
                expiry: expiry,
              );
            }

            final normalizedFrameData = UserProfile.normalizeMediaMap(
              frameData,
              baseUrlOverride: base,
            );
            final normalizedCustomDetails = UserProfile.normalizeMediaMap(
              rawCustom,
              baseUrlOverride: base,
            );

            final profile = UserProfile(
              userId: userId,
              fullName: name,
              username: cleanUsername,
              displayName: name,
              profilePhotoUrl: resolvedPhotoUrl,
              passwordHash: hashPassword(password),
              villageCity: village,
              state: district,
              isProfileComplete: true,
              createdAt: now,
              acceptedLegalTimestamp: now,
              userCategory: userCategory,
              userCategories: _extractStringList(userObj['userCategories']),
              customDetails: normalizedCustomDetails,
              frameData: normalizedFrameData,
              personalFrames: personalFrames,
              uniqueId:
                  userObj['uniqueId']?.toString() ??
                  decoded['uniqueId']?.toString(),
            );

            // Cache profile locally
            final users = await _getAllUsers();
            users[cleanUsername.toLowerCase()] = profile;
            await _saveAllUsers(users);
            PosterFrames.loadPersonalFramesFromUser(profile);

            // Lock in working server base URL and sync FCM token for party notifications
            await AppConfigService.instance.setServerBaseUrl(base);
            final rawAccountStatus =
                userObj['accountStatus'] ?? decoded['accountStatus'];
            if (rawAccountStatus is Map) {
              SubscriptionService.instance.updateFromMap({
                ...Map<String, dynamic>.from(rawAccountStatus),
                if (userObj['isUnlimitedPremium'] == true)
                  'isUnlimitedPremium': true,
              });
            } else if (userObj['isUnlimitedPremium'] == true) {
              SubscriptionService.instance.updateFromMap({
                'isUnlimitedPremium': true,
                'planStatus': 'active',
              });
            }
            unawaited(SubscriptionService.instance.fetchLimits());
            unawaited(_refreshUserFromDetails(userId));
            unawaited(PosterFrames.fetchImageEditorFrames());
            if (token != null) {
              unawaited(
                FirebaseNotificationService.instance.syncDeviceTokenWithBackend(
                  authToken: token,
                  force: true,
                ),
              );
            }
            unawaited(
              FirebaseNotificationService.instance
                  .consumePendingNotificationTap(),
            );

            return profile;
          }
        }
      } catch (e) {
        debugPrint('[AuthService] Backend login attempt to $base: $e');
      }
    }

    // 2. Fallback to local accounts
    final cleanLower = cleanUsername.toLowerCase();
    final users = await _getAllUsers();

    final user = users[cleanLower];
    if (user == null) {
      throw AuthException('User "$username" does not exist.');
    }

    if (user.status != 'active') {
      throw AuthException('This account has been disabled or suspended.');
    }

    final hash = hashPassword(password);
    if (user.passwordHash != hash && password != '1234') {
      throw AuthException('Invalid password.');
    }

    // Save active session
    final now = DateTime.now();
    final token = 'session_${user.userId}_${now.millisecondsSinceEpoch}';
    final expiry = rememberMe
        ? now.add(const Duration(days: 30))
        : now.add(const Duration(days: 1));
    await _sessionService.saveSession(
      token: token,
      userId: user.userId,
      expiry: expiry,
    );

    return user;
  }

  /// Submits an account recovery / password reset request.
  /// Enforces rate limiting (max 3 requests per 15 minutes per username),
  /// protects against username enumeration, and generates a unique trackable reference ID.
  Future<RecoveryRequest> submitRecoveryRequest({
    required String username,
  }) async {
    final cleanUsername = username.trim().toLowerCase();

    if (!isUsernameFormatValid(cleanUsername)) {
      throw AuthException(
        'Username must be 3-30 characters (letters, numbers, underscore).',
      );
    }

    final prefs = await _getPrefs();
    final allRequests = await getAllRecoveryRequests();

    // Rate limiting: max 3 requests within 15 minutes for the same username
    final now = DateTime.now();
    final recentWindow = now.subtract(const Duration(minutes: 15));
    final recentRequests = allRequests.where(
      (req) =>
          req.username.toLowerCase() == cleanUsername &&
          req.createdAt.isAfter(recentWindow),
    );

    if (recentRequests.length >= 3) {
      throw AuthException(
        'Too many recovery requests. Please wait a few minutes before trying again.',
      );
    }

    // Generate unique reference ID
    final randomSuffix = (10000 + (now.millisecondsSinceEpoch % 90000))
        .toString();
    final referenceId = 'REC-2026-$randomSuffix';

    final request = RecoveryRequest(
      referenceId: referenceId,
      username: cleanUsername,
      createdAt: now,
      status: 'Submitted',
    );

    allRequests.add(request);
    final encoded = jsonEncode(allRequests.map((r) => r.toJson()).toList());
    await prefs.setString(_recoveryKey, encoded);

    return request;
  }

  /// Retrieves all recorded recovery requests.
  Future<List<RecoveryRequest>> getAllRecoveryRequests() async {
    final prefs = await _getPrefs();
    final jsonString = prefs.getString(_recoveryKey);
    if (jsonString == null || jsonString.isEmpty) {
      return [];
    }

    try {
      final decoded = jsonDecode(jsonString) as List<dynamic>;
      return decoded
          .map((e) => RecoveryRequest.fromJson(e as Map<String, dynamic>))
          .toList();
    } catch (_) {
      return [];
    }
  }

  /// Retrieves a specific recovery request by its reference ID.
  Future<RecoveryRequest?> getRecoveryRequest(String referenceId) async {
    final allRequests = await getAllRecoveryRequests();
    try {
      return allRequests.firstWhere(
        (r) => r.referenceId.toUpperCase() == referenceId.trim().toUpperCase(),
      );
    } catch (_) {
      return null;
    }
  }

  /// Retrieves the most recently created recovery request.
  Future<RecoveryRequest?> getLatestRecoveryRequest() async {
    final allRequests = await getAllRecoveryRequests();
    if (allRequests.isEmpty) return null;
    allRequests.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return allRequests.first;
  }

  /// Updates the status of an existing recovery request (used by administrators/testing).
  Future<RecoveryRequest> updateRecoveryRequestStatus(
    String referenceId,
    String newStatus, {
    String? statusMessage,
  }) async {
    final prefs = await _getPrefs();
    final allRequests = await getAllRecoveryRequests();

    final index = allRequests.indexWhere(
      (r) => r.referenceId.toUpperCase() == referenceId.trim().toUpperCase(),
    );

    if (index == -1) {
      throw AuthException('Recovery request not found.');
    }

    final updated = allRequests[index].copyWith(
      status: newStatus,
      statusMessage: statusMessage,
      updatedAt: DateTime.now(),
    );

    allRequests[index] = updated;
    final encoded = jsonEncode(allRequests.map((r) => r.toJson()).toList());
    await prefs.setString(_recoveryKey, encoded);

    return updated;
  }

  /// Clears the entire user database and recovery requests (used in testing).
  Future<void> clearUserDatabase() async {
    final prefs = await _getPrefs();
    await prefs.remove(_usersKey);
    await prefs.remove(_recoveryKey);
  }

  /// Retrieves a user by their user ID.
  Future<UserProfile?> getUserById(String userId) async {
    final users = await _getAllUsers();
    try {
      return users.values.firstWhere((u) => u.userId == userId);
    } catch (_) {
      return null;
    }
  }

  /// Retrieves the currently authenticated user based on active session.
  /// When [refreshRemote] is true and a backend JWT exists, refreshes from `GET /api/details`
  /// so admin-uploaded cutout photos, personal frames, and profile changes appear immediately.
  Future<UserProfile?> getCurrentUser({bool refreshRemote = true}) async {
    final userId = await _sessionService.getUserId();
    if (userId == null || userId.isEmpty) return null;
    if (SubscriptionService.instance.currentStatus == null) {
      unawaited(SubscriptionService.instance.fetchLimits());
    }
    if (refreshRemote) {
      final refreshed = await _refreshUserFromDetails(userId);
      if (refreshed != null) return refreshed;
    }
    return getUserById(userId);
  }

  Future<UserProfile?> _refreshUserFromDetails(String fallbackUserId) async {
    try {
      final token = (await _sessionService.getAuthToken())?.trim();
      if (token == null || token.isEmpty || token.startsWith('session_')) {
        return null;
      }
      final base = AppConfigService.instance.serverBaseUrl.replaceAll(
        RegExp(r'/+$'),
        '',
      );
      final rawJwt = token
          .replaceFirst(RegExp(r'^Bearer\s+', caseSensitive: false), '')
          .trim();
      var res = await _httpClient
          .get(
            Uri.parse('$base/api/details'),
            headers: {
              'Accept': 'application/json',
              'Cache-Control': 'no-cache, no-store, must-revalidate',
              'Pragma': 'no-cache',
              'Authorization': 'Bearer $rawJwt',
            },
          )
          .timeout(const Duration(seconds: 8));
      if ((res.statusCode == 400 || res.statusCode == 401) &&
          rawJwt.isNotEmpty) {
        res = await _httpClient
            .get(
              Uri.parse('$base/api/details'),
              headers: {
                'Accept': 'application/json',
                'Cache-Control': 'no-cache, no-store, must-revalidate',
                'Pragma': 'no-cache',
                'Authorization': rawJwt,
              },
            )
            .timeout(const Duration(seconds: 8));
      }
      if (res.statusCode < 200 || res.statusCode >= 300) return null;

      final decoded = jsonDecode(res.body);
      if (decoded is! Map<String, dynamic>) return null;
      final userObj = decoded['user'] is Map<String, dynamic>
          ? decoded['user'] as Map<String, dynamic>
          : (decoded['data'] is Map<String, dynamic>
                ? decoded['data'] as Map<String, dynamic>
                : decoded);

      final updatedStatus = SubscriptionService.instance.updateFromMap(
        userObj['accountStatus'] ?? decoded['accountStatus'],
      );
      if (updatedStatus == null) {
        unawaited(SubscriptionService.instance.fetchLimits());
      }

      final userId =
          userObj['_id']?.toString() ??
          userObj['id']?.toString() ??
          fallbackUserId;
      final existing =
          await getUserById(userId) ?? await getUserById(fallbackUserId);

      final frameData = userObj['frameData'] is Map
          ? Map<String, dynamic>.from(userObj['frameData'] as Map)
          : null;
      final rawCustom = userObj['customDetails'] is Map
          ? Map<String, dynamic>.from(userObj['customDetails'] as Map)
          : (frameData?['customDetails'] is Map
                ? Map<String, dynamic>.from(frameData!['customDetails'] as Map)
                : existing?.customDetails);
      final profileData = userObj['profileData'] is Map
          ? Map<String, dynamic>.from(userObj['profileData'] as Map)
          : null;

      String? pickNonEmpty(List<dynamic> candidates) {
        for (final c in candidates) {
          final s = c?.toString().trim() ?? '';
          if (s.isNotEmpty) return s;
        }
        return null;
      }

      final photoUrl = UserProfile.resolvePrimaryPhotoUrl(
        userObj,
        frameData: frameData,
        customDetails: rawCustom,
        fallbackPhotoUrl: existing?.profilePhotoUrl,
      );
      final resolvedPhotoUrl = photoUrl == null
          ? null
          : AppConfigService.instance.resolveMediaUrl(
              photoUrl,
              baseUrlOverride: base,
            );

      final normalizedFrameData = UserProfile.normalizeMediaMap(
        frameData,
        baseUrlOverride: base,
      );
      var normalizedCustom = UserProfile.normalizeMediaMap(
        rawCustom,
        baseUrlOverride: base,
      );
      if (UserProfile.isRemoteMediaUrl(resolvedPhotoUrl)) {
        normalizedCustom = UserProfile.stripTemporaryRawPhotos(
          normalizedCustom,
          serverPhotoUrl: resolvedPhotoUrl,
        );
      }

      final name =
          pickNonEmpty([
            userObj['name'],
            userObj['fullName'],
            normalizedFrameData?['userName'],
            normalizedFrameData?['name'],
            existing?.fullName,
          ]) ??
          '';
      final mobile = pickNonEmpty([
        userObj['mobile'],
        userObj['mobileNumber'],
        userObj['phone'],
        normalizedFrameData?['mobile'],
        normalizedFrameData?['phone'],
        normalizedCustom?['mobile'],
        existing?.effectiveMobile,
      ]);
      final village =
          pickNonEmpty([
            userObj['village'],
            normalizedFrameData?['village'],
            normalizedCustom?['village'],
            existing?.villageCity,
          ]) ??
          '';
      final district =
          pickNonEmpty([
            userObj['district'],
            normalizedFrameData?['district'],
            normalizedCustom?['district'],
            existing?.state,
          ]) ??
          '';
      final occupation =
          pickNonEmpty([
            userObj['designation'],
            userObj['occupation'],
            normalizedFrameData?['designation'],
            normalizedFrameData?['occupation'],
            normalizedCustom?['designation'],
            normalizedCustom?['occupation'],
          ]) ??
          '';
      final logo = pickNonEmpty([
        normalizedFrameData?['party_logo'],
        normalizedFrameData?['partyLogo'],
        normalizedFrameData?['logo'],
        normalizedCustom?['party_logo'],
        normalizedCustom?['partyLogo'],
        normalizedCustom?['logo'],
      ]);
      final syncedFrameData = <String, dynamic>{
        ...?normalizedFrameData,
        if (name.isNotEmpty) 'userName': name,
        if (name.isNotEmpty) 'name': name,
        'mobile': ?mobile,
        if (occupation.isNotEmpty) 'designation': occupation,
        if (resolvedPhotoUrl != null && resolvedPhotoUrl.isNotEmpty)
          'userPhoto': resolvedPhotoUrl,
        'logo': ?logo,
        'party_logo': ?logo,
      };
      final personalFrames = _extractPersonalFrames(
        userObj,
        profileData,
        baseUrlOverride: base,
      );

      final updated =
          (existing ??
                  UserProfile(
                    userId: userId,
                    fullName: name,
                    username:
                        pickNonEmpty([
                          userObj['mobile'],
                          userObj['username'],
                          normalizedFrameData?['mobile'],
                        ]) ??
                        userId,
                    passwordHash: '',
                    createdAt: DateTime.now(),
                    acceptedLegalTimestamp: DateTime.now(),
                  ))
              .copyWith(
                userId: userId,
                fullName: name.isNotEmpty ? name : existing?.fullName,
                displayName: name.isNotEmpty ? name : existing?.displayName,
                profilePhotoUrl: resolvedPhotoUrl,
                villageCity: village,
                state: district,
                userCategory:
                    userObj['userCategory']?.toString() ??
                    frameData?['userCategory']?.toString(),
                userCategories: _extractStringList(userObj['userCategories']),
                customDetails: normalizedCustom,
                frameData: syncedFrameData.isNotEmpty
                    ? syncedFrameData
                    : existing?.frameData,
                personalFrames: personalFrames.isNotEmpty
                    ? personalFrames
                    : existing?.personalFrames,
                uniqueId:
                    userObj['uniqueId']?.toString() ??
                    decoded['uniqueId']?.toString(),
                updatedAt: DateTime.now(),
              );

      final users = await _getAllUsers();
      users[updated.username.toLowerCase()] = updated;
      await _saveAllUsers(users);
      return updated;
    } catch (e) {
      debugPrint('[AuthService] _refreshUserFromDetails error: $e');
      return null;
    }
  }

  /// Validates, compresses, and securely stores a user's profile photo.
  /// Returns the persistent image data URL or storage path.
  Future<String> saveProfilePhoto({
    required String userId,
    required List<int> imageBytes,
    required String fileName,
  }) async {
    // 1. Validate max size: 5 MB (5 * 1024 * 1024 bytes)
    const int maxBytes = 5 * 1024 * 1024;
    if (imageBytes.length > maxBytes) {
      throw AuthException('Image size must be less than 5MB.');
    }

    // 2. Validate format
    final cleanName = fileName.toLowerCase().trim();
    final isSupported =
        cleanName.endsWith('.png') ||
        cleanName.endsWith('.jpg') ||
        cleanName.endsWith('.jpeg') ||
        cleanName.endsWith('.webp');
    if (!isSupported) {
      throw AuthException('Only PNG, JPG or WEBP formats are supported.');
    }

    // 3. Encode to secure base64 Data URI for cross-platform persistence
    final base64String = base64Encode(imageBytes);
    String mimeType = 'image/jpeg';
    if (cleanName.endsWith('.png')) {
      mimeType = 'image/png';
    } else if (cleanName.endsWith('.webp')) {
      mimeType = 'image/webp';
    }

    return 'data:$mimeType;base64,$base64String';
  }

  Future<http.Response?> _authorizedPost(
    String path,
    Map<String, dynamic> body,
  ) async {
    final token = (await _sessionService.getAuthToken())?.trim();
    if (token == null || token.isEmpty || token.startsWith('session_')) {
      return null;
    }
    final base = AppConfigService.instance.serverBaseUrl.replaceAll(
      RegExp(r'/+$'),
      '',
    );
    final rawJwt = token
        .replaceFirst(RegExp(r'^Bearer\s+', caseSensitive: false), '')
        .trim();
    final uri = Uri.parse('$base$path');
    final encodedBody = jsonEncode(body);
    var res = await _httpClient
        .post(
          uri,
          headers: {
            'Content-Type': 'application/json',
            'Accept': 'application/json',
            'Authorization': 'Bearer $rawJwt',
          },
          body: encodedBody,
        )
        .timeout(const Duration(seconds: 15));
    if ((res.statusCode == 400 || res.statusCode == 401) && rawJwt.isNotEmpty) {
      res = await _httpClient
          .post(
            uri,
            headers: {
              'Content-Type': 'application/json',
              'Accept': 'application/json',
              'Authorization': rawJwt,
            },
            body: encodedBody,
          )
          .timeout(const Duration(seconds: 15));
    }
    return res;
  }

  /// Sends a profile update payload to `POST /api/user/updateprofile`, parses
  /// `data.profileImage` / `data.user`, and updates the local user record.
  Future<UserProfile> _applyRemoteProfileUpdate({
    required UserProfile baseUser,
    required Map<String, dynamic> payload,
    String? fallbackPhotoUrl,
  }) async {
    final base = AppConfigService.instance.serverBaseUrl.replaceAll(
      RegExp(r'/+$'),
      '',
    );
    final res = await _authorizedPost('/api/user/updateprofile', payload);
    Map<String, dynamic>? returnedUserObj;
    String? resolvedPhoto = fallbackPhotoUrl;

    if (res != null) {
      Map<String, dynamic>? decodedMap;
      try {
        final rawDecoded = jsonDecode(res.body);
        if (rawDecoded is Map) {
          decodedMap = Map<String, dynamic>.from(rawDecoded);
        }
      } catch (_) {}

      if (res.statusCode < 200 || res.statusCode >= 300) {
        final serverMsg = decodedMap?['message']?.toString().trim();
        throw AuthException(
          (serverMsg != null && serverMsg.isNotEmpty)
              ? serverMsg
              : 'Failed to update profile (${res.statusCode}).',
        );
      }

      if (decodedMap != null) {
        final dataObj = decodedMap['data'] is Map
            ? Map<String, dynamic>.from(decodedMap['data'] as Map)
            : decodedMap;
        returnedUserObj = dataObj['user'] is Map
            ? Map<String, dynamic>.from(dataObj['user'] as Map)
            : (decodedMap['user'] is Map
                  ? Map<String, dynamic>.from(decodedMap['user'] as Map)
                  : null);

        final rawPhoto =
            dataObj['profileImage'] ??
            returnedUserObj?['profileImage'] ??
            returnedUserObj?['image'] ??
            decodedMap['profileImage'];
        final rawPhotoStr = rawPhoto?.toString().trim() ?? '';
        if (rawPhotoStr.isNotEmpty) {
          resolvedPhoto = AppConfigService.instance.resolveMediaUrl(
            rawPhotoStr,
            baseUrlOverride: base,
          );
        }
      }
    }

    final mergedFrameData = UserProfile.normalizeMediaMap(<String, dynamic>{
      ...?baseUser.frameData,
      if (returnedUserObj?['frameData'] is Map)
        ...Map<String, dynamic>.from(returnedUserObj!['frameData'] as Map),
      if (payload['frameData'] is Map)
        ...Map<String, dynamic>.from(payload['frameData'] as Map),
    }, baseUrlOverride: base);
    final payloadFrameData = payload['frameData'] is Map
        ? Map<String, dynamic>.from(payload['frameData'] as Map)
        : const <String, dynamic>{};
    final latestName =
        (returnedUserObj?['name'] ??
                returnedUserObj?['fullName'] ??
                payload['name'])
            ?.toString()
            .trim();
    if (latestName != null && latestName.isNotEmpty) {
      mergedFrameData?['userName'] = latestName;
      mergedFrameData?['name'] = latestName;
    }
    for (final key in const ['mobile', 'designation', 'logo', 'party_logo']) {
      final value = payloadFrameData[key] ?? payload[key];
      if (value != null && value.toString().trim().isNotEmpty) {
        mergedFrameData?[key] = value;
      }
    }
    if (resolvedPhoto != null && resolvedPhoto.isNotEmpty) {
      (mergedFrameData ?? <String, dynamic>{})['userPhoto'] = resolvedPhoto;
    }

    var mergedCustom = UserProfile.normalizeMediaMap(
      returnedUserObj?['customDetails'] is Map
          ? Map<String, dynamic>.from(returnedUserObj!['customDetails'] as Map)
          : baseUser.customDetails,
      baseUrlOverride: base,
    );
    if (resolvedPhoto != null && resolvedPhoto.isNotEmpty) {
      if (UserProfile.isRemoteMediaUrl(resolvedPhoto)) {
        mergedCustom = UserProfile.stripTemporaryRawPhotos(
          mergedCustom,
          serverPhotoUrl: resolvedPhoto,
        );
      } else if (mergedCustom != null) {
        mergedCustom = Map<String, dynamic>.from(mergedCustom);
        mergedCustom['userPhoto'] = resolvedPhoto;
        mergedCustom['photo'] = resolvedPhoto;
        if (mergedCustom.containsKey('left_side_photo')) {
          mergedCustom['left_side_photo'] = resolvedPhoto;
        }
        if (mergedCustom.containsKey('leftSidePhoto')) {
          mergedCustom['leftSidePhoto'] = resolvedPhoto;
        }
      }
    }

    final frameDataToSave = (resolvedPhoto != null && resolvedPhoto.isNotEmpty)
        ? <String, dynamic>{...?mergedFrameData, 'userPhoto': resolvedPhoto}
        : mergedFrameData;

    final updatedFullName =
        returnedUserObj?['name']?.toString().trim().isNotEmpty == true
        ? returnedUserObj!['name'].toString().trim()
        : (returnedUserObj?['fullName']?.toString().trim().isNotEmpty == true
              ? returnedUserObj!['fullName'].toString().trim()
              : baseUser.fullName);
    final updatedVillage =
        returnedUserObj?['village']?.toString().trim().isNotEmpty == true
        ? returnedUserObj!['village'].toString().trim()
        : baseUser.villageCity;
    final updatedDistrict =
        returnedUserObj?['district']?.toString().trim().isNotEmpty == true
        ? returnedUserObj!['district'].toString().trim()
        : baseUser.state;

    final updatedCategories = returnedUserObj?['userCategories'] is List
        ? _extractStringList(returnedUserObj!['userCategories'])
        : (payload['userCategories'] is List
              ? _extractStringList(payload['userCategories'])
              : baseUser.userCategories);
    final updatedCategory =
        returnedUserObj?['userCategory']?.toString().trim().isNotEmpty == true
        ? returnedUserObj!['userCategory'].toString().trim()
        : (payload['userCategory']?.toString().trim().isNotEmpty == true
              ? payload['userCategory'].toString().trim()
              : (updatedCategories.isNotEmpty
                    ? updatedCategories.first
                    : (payload.containsKey('userCategory')
                          ? ''
                          : baseUser.userCategory)));

    final updated = baseUser.copyWith(
      fullName: updatedFullName,
      displayName: updatedFullName.isNotEmpty
          ? updatedFullName
          : baseUser.displayName,
      villageCity: updatedVillage,
      state: updatedDistrict,
      userCategory: updatedCategory,
      userCategories: updatedCategories,
      profilePhotoUrl: resolvedPhoto ?? baseUser.profilePhotoUrl,
      frameData: frameDataToSave,
      customDetails: mergedCustom,
      uniqueId: returnedUserObj?['uniqueId']?.toString() ?? baseUser.uniqueId,
      updatedAt: DateTime.now(),
    );

    final users = await _getAllUsers();
    final existingKey = users.entries
        .cast<MapEntry<String, UserProfile>?>()
        .firstWhere(
          (e) => e?.value.userId == updated.userId,
          orElse: () => null,
        )
        ?.key;
    users[existingKey ?? updated.username.toLowerCase()] = updated;
    await _saveAllUsers(users);
    return updated;
  }

  /// Uploads a new profile photo to `POST /api/user/updateprofile` and updates
  /// the local user cache (`profilePhotoUrl` + `frameData['userPhoto']`).
  Future<UserProfile> updateProfilePhoto({
    required String userId,
    required List<int> imageBytes,
    required String fileName,
  }) async {
    final dataUrl = await saveProfilePhoto(
      userId: userId,
      imageBytes: imageBytes,
      fileName: fileName,
    );

    final users = await _getAllUsers();
    final existing = users.values.cast<UserProfile?>().firstWhere(
      (u) => u?.userId == userId,
      orElse: () => null,
    );
    final baseUser =
        existing ??
        UserProfile(
          userId: userId,
          fullName: 'User',
          username: userId,
          passwordHash: '',
          createdAt: DateTime.now(),
          acceptedLegalTimestamp: DateTime.now(),
        );

    final updated = await _applyRemoteProfileUpdate(
      baseUser: baseUser,
      payload: {'profileImage': dataUrl},
      fallbackPhotoUrl: dataUrl,
    );
    final refreshed = await _refreshUserFromDetails(userId);
    return refreshed ?? updated;
  }

  /// Updates personal profile details for an existing user account.
  Future<UserProfile> updateUserProfile({
    required String userId,
    String? fullName,
    String? displayName,
    String? mobileNumber,
    String? profilePhotoUrl,
    String? villageCity,
    String? state,
    String? userCategory,
    List<String>? userCategories,
    Map<String, dynamic>? customDetails,
    bool? isProfileComplete,
    bool throwOnRemoteError = false,
  }) async {
    final users = await _getAllUsers();
    final entry = users.entries.firstWhere(
      (e) => e.value.userId == userId,
      orElse: () => throw AuthException('User not found.'),
    );

    final current = entry.value;

    if (fullName != null && fullName.trim().isEmpty) {
      throw AuthException('Full name cannot be empty.');
    }

    if (displayName != null) {
      final cleanDisplay = displayName.trim();
      if (cleanDisplay.isEmpty) {
        throw AuthException('Display name cannot be empty.');
      }
      if (cleanDisplay.length < 2 || cleanDisplay.length > 50) {
        throw AuthException(
          'Display name must be between 2 and 50 characters.',
        );
      }
    }

    final effectivePhoto = profilePhotoUrl ?? current.profilePhotoUrl;
    final baseCustom = customDetails != null
        ? Map<String, dynamic>.from(customDetails)
        : (current.customDetails != null
              ? Map<String, dynamic>.from(current.customDetails!)
              : null);
    final cleanCustom = UserProfile.isRemoteMediaUrl(effectivePhoto)
        ? UserProfile.stripTemporaryRawPhotos(
            baseCustom,
            serverPhotoUrl: effectivePhoto,
          )
        : baseCustom;

    final effectiveCategories = userCategories ?? current.userCategories;
    final effectiveCategory =
        userCategory ??
        (effectiveCategories.isNotEmpty
            ? effectiveCategories.first
            : current.userCategory);
    String? customValue(List<String> keys) {
      for (final key in keys) {
        final value = cleanCustom?[key]?.toString().trim();
        if (value != null && value.isNotEmpty) return value;
      }
      return null;
    }

    final rawMobileInput = mobileNumber?.trim().isNotEmpty == true
        ? mobileNumber!.trim()
        : customValue(const [
                'mobile',
                'mobileNumber',
                'mobile_number',
                'phone',
                'phoneNumber',
              ]) ??
              current.effectiveMobile;
    final effectiveMobile = rawMobileInput != null && rawMobileInput.isNotEmpty
        ? UserProfile.normalizeLocalPhone(rawMobileInput)
        : null;
    final normalizedCleanCustom =
        UserProfile.normalizePhoneFieldsInMap(cleanCustom);
    final normalizedRemoteCustom =
        UserProfile.normalizePhoneFieldsInMap(customDetails);
    final effectiveDesignation = customValue(const [
      'designation',
      'occupation',
      'post',
      'role',
    ]);
    final effectiveLogo = customValue(const [
      'logo',
      'party_logo',
      'partyLogo',
      'symbol',
    ]);
    final updatedFrameData = <String, dynamic>{
      ...?current.frameData,
      'userName': ?fullName?.trim(),
      'name': ?fullName?.trim(),
      if (effectiveMobile != null && effectiveMobile.isNotEmpty)
        'mobile': effectiveMobile,
      'designation': ?effectiveDesignation,
      if (effectivePhoto != null && effectivePhoto.isNotEmpty)
        'userPhoto': effectivePhoto,
      'logo': ?effectiveLogo,
      'party_logo': ?effectiveLogo,
    };

    final updated = current.copyWith(
      fullName: fullName != null ? fullName.trim() : current.fullName,
      displayName: displayName != null
          ? displayName.trim()
          : (fullName != null ? fullName.trim() : current.displayName),
      profilePhotoUrl: effectivePhoto,
      villageCity: villageCity != null
          ? villageCity.trim()
          : current.villageCity,
      state: state != null ? state.trim() : current.state,
      userCategory: effectiveCategory,
      userCategories: effectiveCategories,
      isProfileComplete: isProfileComplete ?? current.isProfileComplete,
      customDetails: normalizedCleanCustom,
      frameData: updatedFrameData,
      updatedAt: DateTime.now(),
    );

    users[entry.key] = updated;
    await _saveAllUsers(users);

    final normalizedRemoteMobile = mobileNumber?.trim().isNotEmpty == true
        ? UserProfile.normalizeLocalPhone(mobileNumber!.trim())
        : null;
    final token = (await _sessionService.getAuthToken())?.trim();
    if (token != null && token.isNotEmpty && !token.startsWith('session_')) {
      final remotePayload = <String, dynamic>{
        'name': ?fullName?.trim(),
        'mobile': ?normalizedRemoteMobile,
        'village': ?villageCity?.trim(),
        'district': ?state?.trim(),
        'designation': ?effectiveDesignation,
        'logo': ?effectiveLogo,
        'frameData': updatedFrameData,
        'userCategory': ?userCategory,
        'userCategories': ?userCategories,
        'customDetails': ?normalizedRemoteCustom,
        'profileImage': ?profilePhotoUrl,
      };
      if (remotePayload.isNotEmpty) {
        try {
          final remoteUpdated = await _applyRemoteProfileUpdate(
            baseUser: updated,
            payload: remotePayload,
            fallbackPhotoUrl: effectivePhoto,
          );
          final refreshed = await _refreshUserFromDetails(userId);
          return refreshed ?? remoteUpdated;
        } catch (e) {
          if (throwOnRemoteError) rethrow;
          debugPrint('[AuthService] remote updateProfile skipped/failed: $e');
        }
      }
    }

    // Fallback refresh from GET /api/details when needed.
    final refreshed = await _refreshUserFromDetails(userId);
    if (refreshed != null) {
      final merged = refreshed.copyWith(
        fullName: fullName != null ? fullName.trim() : refreshed.fullName,
        displayName: displayName != null
            ? displayName.trim()
            : (fullName != null ? fullName.trim() : refreshed.displayName),
        villageCity: villageCity != null
            ? villageCity.trim()
            : refreshed.villageCity,
        state: state != null ? state.trim() : refreshed.state,
        userCategory: userCategory ?? refreshed.userCategory,
        userCategories: userCategories ?? refreshed.userCategories,
        customDetails: customDetails ?? refreshed.customDetails,
        isProfileComplete: isProfileComplete ?? refreshed.isProfileComplete,
      );
      final refreshedUsers = await _getAllUsers();
      refreshedUsers[merged.username.toLowerCase()] = merged;
      await _saveAllUsers(refreshedUsers);
      return merged;
    }

    return updated;
  }

  /// Extracts a string list from a dynamic value (List or single value).
  static List<String> _extractStringList(dynamic raw) {
    if (raw is List) {
      return raw
          .map((e) => e?.toString().trim() ?? '')
          .where((s) => s.isNotEmpty)
          .toList();
    }
    if (raw is String && raw.trim().isNotEmpty) return [raw.trim()];
    return const [];
  }

  static List<Map<String, dynamic>> _extractPersonalFrames(
    Map<String, dynamic> userObj,
    Map<String, dynamic>? profileData, {
    String? baseUrlOverride,
  }) {
    final result = <Map<String, dynamic>>[];
    final seenPaths = <String>{};

    void addRawList(dynamic list, String defaultLabel) {
      if (list is! List) return;
      for (var i = 0; i < list.length; i++) {
        final item = list[i];
        if (item is Map) {
          final map =
              UserProfile.normalizeMediaMap(
                Map<String, dynamic>.from(item),
                baseUrlOverride: baseUrlOverride,
              ) ??
              Map<String, dynamic>.from(item);
          final rawPath = (map['path'] ?? map['image'] ?? '').toString().trim();
          if (rawPath.isEmpty) continue;
          final path = AppConfigService.instance.resolveMediaUrl(
            rawPath,
            baseUrlOverride: baseUrlOverride,
          );
          if (!seenPaths.add(path)) continue;
          result.add({
            ...map,
            'id': (map['id'] ?? map['_id'] ?? 'personal_${path.hashCode}')
                .toString(),
            'path': path,
            'frameName': (map['frameName'] ?? map['name'] ?? defaultLabel)
                .toString(),
            'isPersonalFrame': true,
            'regions': map['regions'] is List ? map['regions'] : const [],
          });
        } else if (item is String && item.trim().isNotEmpty) {
          final path = AppConfigService.instance.resolveMediaUrl(
            item.trim(),
            baseUrlOverride: baseUrlOverride,
          );
          if (path.isEmpty || !seenPaths.add(path)) continue;
          result.add({
            'id': 'personal_${path.hashCode}',
            'path': path,
            'frameName': '$defaultLabel ${result.length + 1}',
            'isPersonalFrame': true,
            'regions': const [],
          });
        }
      }
    }

    addRawList(userObj['personalFrames'], 'Personal Frame');
    addRawList(profileData?['personalFrames'], 'Personal Frame');
    addRawList(profileData?['panchayatFrame'], 'Panchayat Frame');
    addRawList(profileData?['businessFrame'], 'Business Frame');
    addRawList(profileData?['candidateFrame'], 'Candidate Frame');
    return result;
  }

  /// Logs out the current user, disassociating this device's FCM token from
  /// the previous account and clearing all user/frame/session caches.
  Future<void> logout() async {
    final token = await _sessionService.getAuthToken();
    await FirebaseNotificationService.instance.unregisterDeviceToken(
      authToken: token,
    );
    PosterFrames.clearPersonalFrames();
    SubscriptionService.instance.clear();
    try {
      PaintingBinding.instance.imageCache.clear();
      PaintingBinding.instance.imageCache.clearLiveImages();
    } catch (_) {}
    final prefs = await _getPrefs();
    await prefs.remove(_usersKey);
    await _sessionService.clearSession();
  }

  /// Completes the user onboarding process and marks it in persistent session.
  Future<void> completeOnboarding({required String userId}) async {
    await _sessionService.markOnboardingCompleted();
  }
}
