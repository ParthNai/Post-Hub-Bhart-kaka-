import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:panchayat_post/core/routes/app_routes.dart';
import 'package:panchayat_post/core/services/app_config_service.dart';
import 'package:panchayat_post/core/services/session_service.dart';
import 'package:panchayat_post/core/widgets/panchayat_bottom_nav.dart';
import 'package:panchayat_post/features/subscription/domain/models/account_status.dart';

class SubscriptionException implements Exception {
  const SubscriptionException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// Centralized service for account limits, VIP download verification,
/// Razorpay / UPI manual subscriptions, and reactive [statusNotifier].
class SubscriptionService {
  SubscriptionService._({http.Client? httpClient})
    : _httpClient = httpClient ?? http.Client();

  static final SubscriptionService instance = SubscriptionService._();

  final http.Client _httpClient;

  /// Reactive notifier updated whenever `accountStatus` is received from any API.
  final ValueNotifier<AccountStatus?> statusNotifier =
      ValueNotifier<AccountStatus?>(null);

  AccountStatus? get currentStatus => statusNotifier.value;

  bool get watermarkEnabled => statusNotifier.value?.watermarkEnabled ?? false;

  String get _baseUrl =>
      AppConfigService.instance.serverBaseUrl.replaceAll(RegExp(r'/+$'), '');

  Future<Map<String, String>> _authHeaders({bool jsonBody = false}) async {
    final token = (await SessionService().getAuthToken())?.trim();
    return <String, String>{
      'Accept': 'application/json',
      'Cache-Control': 'no-cache, no-store, must-revalidate',
      'Pragma': 'no-cache',
      if (jsonBody) 'Content-Type': 'application/json',
      if (token != null && token.isNotEmpty && !token.startsWith('session_'))
        'Authorization': token,
    };
  }

  /// Updates [statusNotifier] from any raw `accountStatus` JSON map.
  AccountStatus? updateFromMap(Object? raw) {
    if (raw is Map<String, dynamic>) {
      final parsed = AccountStatus.fromJson(raw);
      statusNotifier.value = parsed;
      return parsed;
    }
    if (raw is Map) {
      final parsed = AccountStatus.fromJson(Map<String, dynamic>.from(raw));
      statusNotifier.value = parsed;
      return parsed;
    }
    return null;
  }

  void clear() {
    statusNotifier.value = null;
  }

  /// Calls `GET /api/user/limits` and refreshes [statusNotifier].
  Future<AccountStatus?> fetchLimits({bool throwOnError = false}) async {
    try {
      final headers = await _authHeaders();
      if (!headers.containsKey('Authorization')) return statusNotifier.value;
      final res = await _httpClient
          .get(Uri.parse('$_baseUrl/api/user/limits'), headers: headers)
          .timeout(const Duration(seconds: 10));
      if (res.statusCode >= 200 && res.statusCode < 300) {
        final decoded = jsonDecode(res.body);
        if (decoded is Map<String, dynamic>) {
          final data = decoded['data'];
          final status = updateFromMap(
            data is Map<String, dynamic>
                ? data['accountStatus'] ?? decoded['accountStatus']
                : decoded['accountStatus'],
          );
          if (throwOnError && status == null) {
            throw const FormatException(
              'The limits response did not include accountStatus.',
            );
          }
          return status;
        }
        if (throwOnError) {
          throw const FormatException('Invalid limits response.');
        }
      } else if (throwOnError) {
        throw SubscriptionException(
          _extractMessage(_decodeMap(res.body)) ??
              'Could not refresh subscription limits (${res.statusCode}).',
        );
      }
    } catch (e) {
      debugPrint('SubscriptionService.fetchLimits error: $e');
      if (throwOnError) rethrow;
    }
    return statusNotifier.value;
  }

  /// Calls `GET /api/subscriptions/all` (plans, paymentSettings, accountStatus).
  Future<SubscriptionOverview> fetchPlansAndSettings() async {
    final headers = await _authHeaders();
    final res = await _httpClient
        .get(Uri.parse('$_baseUrl/api/subscriptions/all'), headers: headers)
        .timeout(const Duration(seconds: 12));

    final decoded = _decodeMap(res.body);
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw SubscriptionException(
        _extractMessage(decoded) ?? 'Failed to load subscription plans.',
      );
    }

    final data = decoded['data'] is Map
        ? Map<String, dynamic>.from(decoded['data'] as Map)
        : const <String, dynamic>{};
    final rawList = decoded['data'] is List
        ? decoded['data'] as List
        : (data['plans'] is List
              ? data['plans'] as List
              : (data['subscriptions'] is List
                    ? data['subscriptions'] as List
                    : const []));
    final plans = rawList
        .whereType<Map>()
        .map((e) => SubscriptionPlan.fromJson(Map<String, dynamic>.from(e)))
        .toList();

    final rawPayment = decoded['paymentSettings'] is Map
        ? Map<String, dynamic>.from(decoded['paymentSettings'] as Map)
        : (data['paymentSettings'] is Map
              ? Map<String, dynamic>.from(data['paymentSettings'] as Map)
              : <String, dynamic>{
                  if (decoded['razorpayKeyId'] != null)
                    'razorpayKeyId': decoded['razorpayKeyId'],
                });
    final paymentSettings = PaymentSettings.fromJson(rawPayment);

    final status = updateFromMap(
      data['accountStatus'] ?? decoded['accountStatus'],
    );

    return SubscriptionOverview(
      plans: plans,
      paymentSettings: paymentSettings,
      accountStatus: status ?? statusNotifier.value,
    );
  }

  /// Calls `GET /api/subscriptions/status` (accountStatus, paymentSettings, history).
  Future<SubscriptionOverview> fetchStatus() async {
    final headers = await _authHeaders();
    if (!headers.containsKey('Authorization')) {
      return SubscriptionOverview(
        plans: const [],
        paymentSettings: const PaymentSettings(),
        accountStatus: statusNotifier.value,
      );
    }
    final res = await _httpClient
        .get(Uri.parse('$_baseUrl/api/subscriptions/status'), headers: headers)
        .timeout(const Duration(seconds: 12));

    final decoded = _decodeMap(res.body);
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw SubscriptionException(
        _extractMessage(decoded) ?? 'Failed to load subscription status.',
      );
    }

    final data = decoded['data'] is Map
        ? Map<String, dynamic>.from(decoded['data'] as Map)
        : decoded;
    final status = updateFromMap(data['accountStatus']);
    final paymentSettings = data['paymentSettings'] is Map
        ? PaymentSettings.fromJson(
            Map<String, dynamic>.from(data['paymentSettings'] as Map),
          )
        : const PaymentSettings();
    final rawHistory = data['history'] is List
        ? data['history'] as List
        : const [];
    final history = rawHistory
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();

    return SubscriptionOverview(
      plans: const [],
      paymentSettings: paymentSettings,
      accountStatus: status ?? statusNotifier.value,
      history: history,
    );
  }

  /// Calls `POST /api/subscriptions/initiateorder` with `{ subscriptionId }`.
  Future<RazorpayOrderInfo> createRazorpayOrder(String subscriptionId) async {
    final headers = await _authHeaders(jsonBody: true);
    final res = await _httpClient
        .post(
          Uri.parse('$_baseUrl/api/subscriptions/initiateorder'),
          headers: headers,
          body: jsonEncode({'subscriptionId': subscriptionId}),
        )
        .timeout(const Duration(seconds: 15));

    final decoded = _decodeMap(res.body);
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw SubscriptionException(
        _extractMessage(decoded) ?? 'Failed to initialize payment order.',
      );
    }

    final data = decoded['data'] is Map
        ? Map<String, dynamic>.from(decoded['data'] as Map)
        : const <String, dynamic>{};
    final orderData = data['order'] is Map
        ? Map<String, dynamic>.from(data['order'] as Map)
        : data;
    final orderId = (orderData['id'] ?? orderData['orderId'] ?? '')
        .toString()
        .trim();
    final keyId =
        (decoded['keyId'] ??
                decoded['razorpayKeyId'] ??
                data['keyId'] ??
                data['razorpayKeyId'] ??
                '')
            .toString()
            .trim();
    if (orderId.isEmpty || keyId.isEmpty) {
      throw const SubscriptionException(
        'Server returned incomplete Razorpay order details.',
      );
    }

    return RazorpayOrderInfo(
      orderId: orderId,
      keyId: keyId,
      amount: (orderData['amount'] as num?)?.toInt() ?? 0,
      currency: (orderData['currency'] ?? 'INR').toString(),
    );
  }

  /// Calls `POST /api/subscriptions/purchase` after Razorpay payment success.
  Future<AccountStatus?> verifyRazorpayPurchase({
    required String subscriptionId,
    required String orderId,
    required String paymentId,
    required String signature,
  }) async {
    final headers = await _authHeaders(jsonBody: true);
    final res = await _httpClient
        .post(
          Uri.parse('$_baseUrl/api/subscriptions/purchase'),
          headers: headers,
          body: jsonEncode({
            'subscriptionId': subscriptionId,
            'orderId': orderId,
            'paymentId': paymentId,
            'signature': signature,
          }),
        )
        .timeout(const Duration(seconds: 15));

    final decoded = _decodeMap(res.body);
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw SubscriptionException(
        _extractMessage(decoded) ?? 'Payment verification failed.',
      );
    }

    final data = decoded['data'] is Map
        ? Map<String, dynamic>.from(decoded['data'] as Map)
        : decoded;
    return updateFromMap(data['accountStatus']) ??
        updateFromMap(decoded['accountStatus']);
  }

  /// Calls `POST /api/subscriptions/purchase` for `upi_manual`.
  /// Returns the server confirmation message (pending admin approval).
  Future<String> submitUpiManualPurchase({
    required String subscriptionId,
    required String transactionRef,
  }) async {
    final headers = await _authHeaders(jsonBody: true);
    final res = await _httpClient
        .post(
          Uri.parse('$_baseUrl/api/subscriptions/purchase'),
          headers: headers,
          body: jsonEncode({
            'subscriptionId': subscriptionId,
            'paymentMethod': 'upi_manual',
            'transactionRef': transactionRef.trim(),
          }),
        )
        .timeout(const Duration(seconds: 15));

    final decoded = _decodeMap(res.body);
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw SubscriptionException(
        _extractMessage(decoded) ?? 'Could not submit UPI transaction.',
      );
    }

    return _extractMessage(decoded) ??
        'UPI payment submitted for admin verification. Your plan will unlock once approved.';
  }

  /// Calls `GET /api/user/verifydownload` before exporting/downloading.
  Future<DownloadVerifyResult> verifyDownload({
    String? imageId,
    String? subCategoryId,
    String? festivalId,
  }) async {
    try {
      final headers = await _authHeaders();
      if (!headers.containsKey('Authorization')) {
        return DownloadVerifyResult(
          allowed: false,
          code: 'SUBSCRIPTION_REQUIRED',
          message: 'Sign in to verify your download limit.',
          accountStatus: statusNotifier.value,
        );
      }

      final params = <String, String>{};
      if (imageId != null &&
          imageId.trim().isNotEmpty &&
          _isObjectId(imageId)) {
        params['imageId'] = imageId.trim();
      }
      if (subCategoryId != null &&
          subCategoryId.trim().isNotEmpty &&
          _isObjectId(subCategoryId)) {
        params['subCategoryId'] = subCategoryId.trim();
      }
      if (festivalId != null &&
          festivalId.trim().isNotEmpty &&
          _isObjectId(festivalId)) {
        params['festivalId'] = festivalId.trim();
      }

      final uri = Uri.parse('$_baseUrl/api/user/verifydownload')
          .replace(queryParameters: params.isEmpty ? null : params);
      final res = await _httpClient
          .get(uri, headers: headers)
          .timeout(const Duration(seconds: 10));

      final decoded = _decodeMap(res.body);
      final data = decoded['data'] is Map
          ? Map<String, dynamic>.from(decoded['data'] as Map)
          : const <String, dynamic>{};
      final status = updateFromMap(
        data['accountStatus'] ?? decoded['accountStatus'],
      );

      if (res.statusCode == 403) {
        final code =
            (decoded['code'] ?? data['reason'] ?? data['blockReason'] ?? '')
                .toString()
                .trim();
        return DownloadVerifyResult(
          allowed: false,
          code: code,
          message: _extractMessage(decoded),
          accountStatus: status,
        );
      }

      if (res.statusCode >= 200 && res.statusCode < 300) {
        final allowedValue = data.containsKey('allowed')
            ? data['allowed']
            : decoded['allowed'];
        return DownloadVerifyResult(
          allowed: allowedValue == true && status?.blocked != true,
          code: allowedValue == true ? '' : 'SUBSCRIPTION_REQUIRED',
          message: allowedValue == true
              ? null
              : _extractMessage(decoded) ??
                    'A subscription is required to continue.',
          accountStatus: status,
        );
      }

      return DownloadVerifyResult(
        allowed: false,
        code: (decoded['code'] ?? 'SUBSCRIPTION_REQUIRED').toString(),
        message:
            _extractMessage(decoded) ??
            'Could not verify your download limit. Please try again.',
        accountStatus: statusNotifier.value,
      );
    } catch (e) {
      debugPrint('SubscriptionService.verifyDownload error: $e');
      return DownloadVerifyResult(
        allowed: false,
        code: 'SUBSCRIPTION_REQUIRED',
        message: 'Could not verify your download limit. Please try again.',
        accountStatus: statusNotifier.value,
      );
    }
  }

  /// Generates a unique per-export `requestId` so retries are idempotent.
  String generateRequestId() {
    final ts = DateTime.now().microsecondsSinceEpoch;
    // Keep bit-shift within signed 32-bit range so Flutter Web (JS) never overflows to 0.
    final rand = Random.secure().nextInt(0x7FFFFFFF).toRadixString(16);
    return 'export_${ts}_$rand';
  }

  /// Atomically deducts 1 credit via `POST /api/user/consume-credit` using
  /// [requestId] for idempotency.
  Future<AccountStatus?> consumeCredit({
    String? imageId,
    String? scope,
    required String requestId,
  }) async {
    try {
      final headers = await _authHeaders(jsonBody: true);
      if (!headers.containsKey('Authorization')) return statusNotifier.value;

      final body = <String, dynamic>{
        'requestId': requestId,
        if (imageId != null &&
            imageId.trim().isNotEmpty &&
            _isObjectId(imageId))
          'imageId': imageId.trim(),
        if (scope != null && scope.trim().isNotEmpty) 'scope': scope.trim(),
      };

      final res = await _httpClient
          .post(
            Uri.parse('$_baseUrl/api/user/consume-credit'),
            headers: headers,
            body: jsonEncode(body),
          )
          .timeout(const Duration(seconds: 10));

      final decoded = _decodeMap(res.body);
      if (res.statusCode < 200 || res.statusCode >= 300) {
        throw SubscriptionException(
          _extractMessage(decoded) ??
              'Could not record this download (${res.statusCode}).',
        );
      }
      final data = decoded['data'] is Map
          ? Map<String, dynamic>.from(decoded['data'] as Map)
          : decoded;
      return updateFromMap(data['accountStatus'] ?? decoded['accountStatus']);
    } catch (e) {
      debugPrint('SubscriptionService.consumeCredit error: $e');
      rethrow;
    }
  }

  /// Calls `GET /api/user/incrementdownload?imageId=<id>&requestId=<id>` after successful export/save.
  Future<AccountStatus?> incrementDownload({
    String? imageId,
    String? requestId,
  }) async {
    try {
      final headers = await _authHeaders();
      if (!headers.containsKey('Authorization')) return statusNotifier.value;

      final params = <String, String>{};
      if (imageId != null &&
          imageId.trim().isNotEmpty &&
          _isObjectId(imageId)) {
        params['imageId'] = imageId.trim();
      }
      if (requestId != null && requestId.trim().isNotEmpty) {
        params['requestId'] = requestId.trim();
      }

      final uri = Uri.parse('$_baseUrl/api/user/incrementdownload')
          .replace(queryParameters: params.isEmpty ? null : params);
      final res = await _httpClient
          .get(uri, headers: headers)
          .timeout(const Duration(seconds: 10));

      final decoded = _decodeMap(res.body);
      final data = decoded['data'] is Map
          ? Map<String, dynamic>.from(decoded['data'] as Map)
          : decoded;
      return updateFromMap(data['accountStatus'] ?? decoded['accountStatus']);
    } catch (e) {
      debugPrint('SubscriptionService.incrementDownload error: $e');
    }
    return statusNotifier.value;
  }

  /// Runs download verification and handles `SUBSCRIPTION_REQUIRED`,
  /// `NO_CREDITS_REMAINING`, `FREE_TIER_EXHAUSTED`, `PLAN_EXPIRED`, or
  /// `DOWNLOAD_LIMIT_REACHED` UI flows automatically.
  /// Returns `true` if the user is allowed to proceed with export/download.
  Future<bool> checkDownloadGate(
    BuildContext context, {
    String? imageId,
    String? subCategoryId,
    String? festivalId,
  }) async {
    final result = await verifyDownload(
      imageId: imageId,
      subCategoryId: subCategoryId,
      festivalId: festivalId,
    );

    if (result.allowed) return true;
    if (!context.mounted) return false;

    await Navigator.of(context).pushNamed(AppRoutes.subscription);
    return false;
  }

  /// Shows the Plan / Credits Exhausted paywall dialog with Upgrade and WhatsApp Help actions.
  Future<void> showPaywallDialog(
    BuildContext context, {
    AccountStatus? status,
    String? customMessage,
  }) async {
    final st = status ?? statusNotifier.value;
    final usedText = st != null && !st.isUnlimited
        ? '${st.usedCredits}/${st.totalCredits} posts used (${st.planStatus})'
        : (st?.planStatus ?? 'exhausted');
    final msg =
        customMessage ??
        (st?.planStatus == 'expired'
            ? 'Your subscription plan has expired. Renew or upgrade to continue creating posters.'
            : 'You have used all available post credits ($usedText). Upgrade your plan to unlock more posts.');

    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Row(
          children: [
            Icon(Icons.workspace_premium_rounded, color: Color(0xFFD97706)),
            SizedBox(width: 8),
            Expanded(
              child: Text(
                'Credits Exhausted',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
              ),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(msg),
            if (st != null) ...[
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xFFFEF2F2),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: const Color(0xFFFECACA)),
                ),
                child: Text(
                  'Plan: ${st.planName} • Status: ${st.planStatus.toUpperCase()} • $usedText',
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF991B1B),
                  ),
                ),
              ),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.of(ctx).pop();
              openWhatsAppSupport(uniqueId: st?.uniqueId, context: context);
            },
            child: const Text('Help (WhatsApp)'),
          ),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF7654C8),
              foregroundColor: Colors.white,
            ),
            onPressed: () {
              Navigator.of(ctx).pop();
              Navigator.of(context).pushNamed(AppRoutes.subscription);
            },
            icon: const Icon(Icons.bolt_rounded, size: 18),
            label: const Text('Buy Plan / Upgrade'),
          ),
        ],
      ),
    );
  }

  static bool _isObjectId(String value) =>
      RegExp(r'^[a-fA-F0-9]{24}$').hasMatch(value.trim());

  static Map<String, dynamic> _decodeMap(String body) {
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map<String, dynamic>) return decoded;
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
    } catch (_) {}
    return const {};
  }

  static String? _extractMessage(Map<String, dynamic> map) {
    final msg = map['message'];
    if (msg is String && msg.trim().isNotEmpty) return msg.trim();
    return null;
  }
}
