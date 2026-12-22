import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../models/app_remote_config.dart';

/// Singleton service that manages fetching, caching, and live updates
/// of the Admin Panel screen & layout configurations.
class AppConfigService {
  AppConfigService._();

  static final AppConfigService instance = AppConfigService._();

  static const String _cacheKey = 'posthub_remote_config_cache';
  static const String _customServerUrlKey = 'posthub_server_base_url';

  /// Default API port and endpoint
  static const String configEndpoint = '/api/app/config';

  /// In-memory reactive config state
  late final ValueNotifier<AppRemoteConfig> configNotifier =
      ValueNotifier<AppRemoteConfig>(AppRemoteConfig.defaultConfig());

  /// Current active config getter
  AppRemoteConfig get config => configNotifier.value;

  String? _cachedServerUrl;
  bool _isInitialized = false;
  bool _isLoading = false;
  Future<bool>? _refreshInProgress;
  DateTime? _lastSyncedAt;
  String? _syncError;
  final Map<String, _AdminListCacheEntry> _adminListCache = {};

  bool get isLoading => _isLoading;
  DateTime? get lastSyncedAt => _lastSyncedAt;
  String? get syncError => _syncError;

  /// Candidate server base URLs to test in order of network priority
  List<String> get candidateUrls {
    if (kIsWeb) {
      final isHttpsPage = Uri.base.scheme == 'https';
      final bases = <String>{
        if (Uri.base.host.contains('kparkit.com') &&
            (Uri.base.scheme == 'http' || Uri.base.scheme == 'https'))
          '${Uri.base.scheme}://${Uri.base.host}${Uri.base.hasPort ? ':${Uri.base.port}' : ''}',
        'https://panchayat.kparkit.com',
        if (!isHttpsPage) ...[
          'http://panchayat.kparkit.com',
          'http://187.127.190.2',
          'http://panchayat.kparkit.com:3000',
          'http://187.127.190.2:3000',
        ],
      };
      return bases.toList();
    }
    return const [
      'https://panchayat.kparkit.com',
      'http://panchayat.kparkit.com',
      'http://187.127.190.2',
      'http://panchayat.kparkit.com:3000',
      'http://187.127.190.2:3000',
      'http://187.127.190.2:4000',
    ];
  }

  /// Determines the best default server host for the current runtime platform.
  String get defaultServerUrl {
    if (kIsWeb &&
        Uri.base.host.contains('kparkit.com') &&
        (Uri.base.scheme == 'http' || Uri.base.scheme == 'https')) {
      return '${Uri.base.scheme}://${Uri.base.host}${Uri.base.hasPort ? ':${Uri.base.port}' : ''}';
    }
    return 'https://panchayat.kparkit.com';
  }

  /// Get current effective server URL
  String get serverBaseUrl => _cachedServerUrl ?? defaultServerUrl;

  /// Updates and persists custom server base URL (e.g. for testing with local IP or production domain)
  Future<void> setServerBaseUrl(String url) async {
    final cleanUrl = url.trim().replaceAll(RegExp(r'/+$'), '');
    _cachedServerUrl = cleanUrl;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_customServerUrlKey, cleanUrl);
    await refreshConfig();
  }

  /// Initializes the service:
  /// 1. Reads saved server URL from SharedPreferences.
  /// 2. Restores previously cached configuration instantly (zero launch lag).
  /// 3. Asynchronously fetches the latest published configuration from the Admin API.
  Future<void> initialize() async {
    if (_isInitialized) return;
    _isInitialized = true;

    try {
      final prefs = await SharedPreferences.getInstance();

      // Restore custom server URL if previously set (ignore stale local/insecure URLs)
      final savedUrl = prefs.getString(_customServerUrlKey);
      if (savedUrl != null && savedUrl.isNotEmpty) {
        final isStaleLocal =
            savedUrl.contains('127.0.0.1') ||
            savedUrl.contains('localhost') ||
            savedUrl.contains('10.0.2.2') ||
            savedUrl.contains('192.168.');
        if (isStaleLocal) {
          await prefs.remove(_customServerUrlKey);
        } else if (savedUrl.replaceAll(RegExp(r'/+$'), '') ==
            'http://panchayat.kparkit.com') {
          _cachedServerUrl = 'https://panchayat.kparkit.com';
          await prefs.setString(_customServerUrlKey, _cachedServerUrl!);
        } else if (kIsWeb &&
            Uri.base.scheme == 'https' &&
            savedUrl.startsWith('http://')) {
          await prefs.remove(_customServerUrlKey);
        } else {
          _cachedServerUrl = savedUrl;
        }
      }

      // Restore cached config
      final cachedJsonStr = prefs.getString(_cacheKey);
      if (cachedJsonStr != null && cachedJsonStr.isNotEmpty) {
        try {
          final decoded = jsonDecode(cachedJsonStr) as Map<String, dynamic>;
          configNotifier.value = AppRemoteConfig.fromJson(decoded);
          debugPrint(
            '[AppConfigService] Restored cached config from ${configNotifier.value.publishedAt}',
          );
        } catch (e) {
          debugPrint('[AppConfigService] Error reading cached config: $e');
        }
      }
    } catch (e) {
      debugPrint('[AppConfigService] SharedPreferences error during init: $e');
    }

    // Trigger non-blocking remote sync with a short 3.5s timeout
    unawaited(refreshConfig());
  }

  /// Fetches published configuration from the Admin Panel (/api/app/config).
  /// Updates local cache and notifies all listening UI widgets.
  Future<bool> refreshConfig() {
    final inProgress = _refreshInProgress;
    if (inProgress != null) return inProgress;
    final future = _performConfigRefresh();
    _refreshInProgress = future;
    return future.whenComplete(() {
      if (identical(_refreshInProgress, future)) {
        _refreshInProgress = null;
      }
    });
  }

  Future<bool> waitForInitialConfigSync() {
    final inProgress = _refreshInProgress;
    if (inProgress != null) return inProgress;
    if (_lastSyncedAt != null) return Future<bool>.value(true);
    if (_isInitialized) return Future<bool>.value(false);
    return refreshConfig();
  }

  Future<bool> _performConfigRefresh() async {
    _isLoading = true;
    _syncError = null;

    final bases = <String>{
      serverBaseUrl.replaceAll(RegExp(r'/+$'), ''),
      ...candidateUrls,
    }.toList();

    try {
      for (var i = 0; i < bases.length; i++) {
        final base = bases[i];
        final targetUrl = '$base$configEndpoint';
        debugPrint(
          '[AppConfigService] Fetching remote screen config from: $targetUrl',
        );
        try {
          final response = await http
              .get(
                Uri.parse(targetUrl),
                headers: const {'Accept': 'application/json'},
              )
              .timeout(Duration(milliseconds: i == 0 ? 6000 : 4000));

          if (response.statusCode == 200) {
            final decoded = jsonDecode(response.body) as Map<String, dynamic>;
            final newConfig = AppRemoteConfig.fromJson(decoded);

            configNotifier.value = newConfig;
            _lastSyncedAt = DateTime.now();
            _syncError = null;

            // Persist to local cache for offline startup
            try {
              final prefs = await SharedPreferences.getInstance();
              await prefs.setString(_cacheKey, response.body);
            } catch (_) {}

            debugPrint(
              '[AppConfigService] Successfully synced ${newConfig.screens.length} screens from admin panel!',
            );
            return true;
          } else {
            _syncError = 'Server returned status ${response.statusCode}';
            debugPrint(
              '[AppConfigService] Server returned error status: ${response.statusCode}',
            );
            break;
          }
        } catch (e) {
          _syncError = e.toString();
          debugPrint(
            '[AppConfigService] Network fetch skipped/failed ($targetUrl): $e',
          );
        }
      }
    } finally {
      _isLoading = false;
    }

    return false;
  }

  /// Fetches support settings from `GET /api/app/support` and updates [configNotifier].
  Future<void> fetchSupportSettings() async {
    try {
      final res = await http
          .get(
            Uri.parse('$serverBaseUrl/api/app/support'),
            headers: const {
              'Accept': 'application/json',
              'Cache-Control': 'no-cache',
            },
          )
          .timeout(const Duration(seconds: 6));
      if (res.statusCode == 200) {
        final raw = jsonDecode(res.body);
        if (raw is Map<String, dynamic>) {
          final data = raw['data'] is Map<String, dynamic>
              ? raw['data'] as Map<String, dynamic>
              : raw;
          final supportObj = data['support'] is Map<String, dynamic>
              ? data['support'] as Map<String, dynamic>
              : data;
          final current = configNotifier.value;
          final mergedJson = current.toJson()..['support'] = supportObj;
          final parsed = AppRemoteConfig.fromJson(mergedJson);
          configNotifier.value = AppRemoteConfig(
            platform: current.platform,
            schemaVersion: current.schemaVersion,
            publishedAt: current.publishedAt,
            appIconUrl: current.appIconUrl,
            logoUrl: current.logoUrl,
            preloaderEnabled: current.preloaderEnabled,
            preloaderPrimaryColor: current.preloaderPrimaryColor,
            preloaderSecondaryColor: current.preloaderSecondaryColor,
            preloaderDurationMs: current.preloaderDurationMs,
            preloaderMediaType: current.preloaderMediaType,
            preloaderVideoUrl: current.preloaderVideoUrl,
            preloaderTagline: current.preloaderTagline,
            preloaderBgGradient: current.preloaderBgGradient,
            preloaderDurationSeconds: current.preloaderDurationSeconds,
            preloaderSkipButtonEnabled: current.preloaderSkipButtonEnabled,
            preloaderShowVersion: current.preloaderShowVersion,
            preloaderVideoFit: current.preloaderVideoFit,
            preloaderVideoMuted: current.preloaderVideoMuted,
            preloaderVideoLoop: current.preloaderVideoLoop,
            themeMode: current.themeMode,
            primaryAccentColor: current.primaryAccentColor,
            backgroundColor: current.backgroundColor,
            cardRadius: current.cardRadius,
            headerStyle: current.headerStyle,
            isHeroVisible: current.isHeroVisible,
            heroImageUrl: current.heroImageUrl,
            heroImageUrls: current.heroImageUrls,
            heroSlideIntervalSeconds: current.heroSlideIntervalSeconds,
            heroBadge: current.heroBadge,
            heroHeadline: current.heroHeadline,
            heroSubtitle: current.heroSubtitle,
            screens: current.screens,
            templates: current.templates,
            adminWhatsappNumber: parsed.adminWhatsappNumber,
            whatsappDigits: parsed.whatsappDigits,
            whatsappUrl: parsed.whatsappUrl,
            supportShowInHelpPage: parsed.supportShowInHelpPage,
            supportDefaultMessage: parsed.supportDefaultMessage,
            supportEmail: parsed.supportEmail,
            frameStore: current.frameStore,
          );
        }
      }
    } catch (e) {
      debugPrint('[AppConfigService] fetchSupportSettings error: $e');
    }
  }

  /// Helper to get a screen config directly
  RemoteScreenConfig? getScreen(String key) => config.getScreen(key);

  /// Helper to check if a screen is visible
  bool isScreenVisible(String key, {bool fallback = true}) =>
      config.isScreenVisible(key, fallback: fallback);

  /// Resolves relative media paths (e.g. /uploaded/... or /templates/...) to full URLs.
  String resolveMediaUrl(String? path, {String? baseUrlOverride}) {
    if (path == null) return '';
    final trimmed = path.trim();
    if (trimmed.isEmpty) return '';
    final lower = trimmed.toLowerCase();
    // Strip leaked server filesystem prefixes such as
    // `/root/panchayat-admin/panchayatpostbackend/uploaded/...`
    if (!trimmed.startsWith('http://') &&
        !trimmed.startsWith('https://') &&
        !trimmed.startsWith('data:') &&
        !trimmed.startsWith('assets/')) {
      final uploadedMatch = RegExp(
        r'(?:^|[\\/])(uploaded[\\/].+)$',
        caseSensitive: false,
      ).firstMatch(trimmed);
      if (uploadedMatch != null) {
        final rel = uploadedMatch.group(1)!.replaceAll('\\', '/');
        final base = (baseUrlOverride ?? serverBaseUrl).replaceAll(
          RegExp(r'/+$'),
          '',
        );
        return '$base/$rel';
      }
    }
    if (lower.startsWith('file://') ||
        lower.startsWith('content://') ||
        lower.startsWith('/data/') ||
        lower.startsWith('/storage/') ||
        RegExp(r'^[a-z]:[\\/]', caseSensitive: false).hasMatch(trimmed)) {
      return trimmed;
    }
    if (trimmed.startsWith('http://') ||
        trimmed.startsWith('https://') ||
        trimmed.startsWith('data:') ||
        trimmed.startsWith('assets/')) {
      final mediaUri = Uri.tryParse(trimmed);
      if (mediaUri != null &&
          (mediaUri.scheme == 'http' || mediaUri.scheme == 'https')) {
        final mediaHost = mediaUri.host.toLowerCase();
        final shouldUpgradeKparkitHttps =
            mediaUri.scheme == 'http' &&
            mediaHost == 'panchayat.kparkit.com' &&
            (kIsWeb ||
                (baseUrlOverride == null &&
                    serverBaseUrl.startsWith('https://')));
        if (shouldUpgradeKparkitHttps) {
          return mediaUri.replace(scheme: 'https').toString();
        }
        final isLoopback =
            mediaHost == 'localhost' ||
            mediaHost == '127.0.0.1' ||
            mediaHost == '::1' ||
            mediaHost == '10.0.2.2';
        final configuredBase = Uri.tryParse(
          (baseUrlOverride ?? serverBaseUrl).replaceAll(RegExp(r'/+$'), ''),
        );
        if (isLoopback &&
            configuredBase != null &&
            configuredBase.host.isNotEmpty &&
            configuredBase.host.toLowerCase() != 'localhost' &&
            configuredBase.host != '127.0.0.1' &&
            configuredBase.host != '::1' &&
            configuredBase.host != '10.0.2.2') {
          return configuredBase
              .replace(
                path: mediaUri.path,
                query: mediaUri.hasQuery ? mediaUri.query : null,
                fragment: mediaUri.hasFragment ? mediaUri.fragment : null,
              )
              .toString();
        }
      }
      return trimmed;
    }
    final base = (baseUrlOverride ?? serverBaseUrl).replaceAll(
      RegExp(r'/+$'),
      '',
    );
    final cleanPath = trimmed.startsWith('/') ? trimmed : '/$trimmed';
    return '$base$cleanPath';
  }

  List<String> get _adminApiBases {
    final bases = <String>{
      serverBaseUrl.replaceAll(RegExp(r'/+$'), ''),
      ...candidateUrls,
    };
    return bases.toList();
  }

  /// Reads persisted admin list from SharedPreferences synchronously/fast for instant startup.
  Future<List<Map<String, dynamic>>> getCachedAdminList(String cacheKey) async {
    final key = '${serverBaseUrl}_$cacheKey';
    final mem = _adminListCache[key];
    if (mem != null && mem.items.isNotEmpty) {
      return mem.items.map((item) => Map<String, dynamic>.from(item)).toList();
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('posthub_admin_cache_$cacheKey');
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is List) {
          final items = decoded
              .whereType<Map>()
              .map((m) => Map<String, dynamic>.from(m))
              .toList();
          if (items.isNotEmpty) {
            _adminListCache[key] = _AdminListCacheEntry(
              cachedAt: DateTime.fromMillisecondsSinceEpoch(0),
              items: items,
            );
            return items
                .map((item) => Map<String, dynamic>.from(item))
                .toList();
          }
        }
      }
    } catch (_) {}
    return const [];
  }

  Future<List<Map<String, dynamic>>> _fetchAdminList(
    String cacheKey,
    List<String> endpoints,
  ) async {
    final key = '${serverBaseUrl}_$cacheKey';
    final cached = _adminListCache[key];
    if (cached != null &&
        DateTime.now().difference(cached.cachedAt) <
            const Duration(minutes: 3)) {
      return cached.items
          .map((item) => Map<String, dynamic>.from(item))
          .toList();
    }

    for (var baseIdx = 0; baseIdx < _adminApiBases.length; baseIdx++) {
      final base = _adminApiBases[baseIdx];
      final timeoutMs = baseIdx == 0 ? 8000 : 4500;
      for (final endpoint in endpoints) {
        try {
          final response = await http
              .get(
                Uri.parse('$base$endpoint'),
                headers: const {'Accept': 'application/json'},
              )
              .timeout(Duration(milliseconds: timeoutMs));

          if (response.statusCode == 200) {
            final decoded = jsonDecode(response.body);
            final list = decoded is Map<String, dynamic>
                ? (decoded['data'] as List<dynamic>? ?? const [])
                : (decoded is List<dynamic> ? decoded : const []);
            final items = list.whereType<Map>().map((item) {
              return {
                ...Map<String, dynamic>.from(item),
                '_resolvedBase': base,
              };
            }).toList();
            _adminListCache[key] = _AdminListCacheEntry(
              cachedAt: DateTime.now(),
              items: items,
            );
            unawaited(() async {
              try {
                final prefs = await SharedPreferences.getInstance();
                await prefs.setString(
                  'posthub_admin_cache_$cacheKey',
                  jsonEncode(items),
                );
              } catch (_) {}
            }());
            return items
                .map((item) => Map<String, dynamic>.from(item))
                .toList();
          }
        } catch (_) {}
      }
    }
    return cached?.items
            .map((item) => Map<String, dynamic>.from(item))
            .toList() ??
        const [];
  }

  Future<List<Map<String, dynamic>>> getCachedAdminFestivals() =>
      getCachedAdminList('festivals');

  Future<List<Map<String, dynamic>>> getCachedAdminSliders() =>
      getCachedAdminList('sliders');

  /// Fetches live festivals uploaded in the Admin Panel (/adminapi/festivals).
  Future<List<Map<String, dynamic>>> fetchAdminFestivals() async {
    return _fetchAdminList('festivals', const [
      '/adminapi/festivals',
      '/adminapi/festival',
    ]);
  }

  /// Fetches live sliders / hero banners uploaded in the Admin Panel (/adminapi/sliders).
  Future<List<Map<String, dynamic>>> fetchAdminSliders() async {
    return _fetchAdminList('sliders', const [
      '/adminapi/sliders',
      '/adminapi/slider',
    ]);
  }

  /// Fetches live custom poster frames uploaded in the Admin Panel (/adminapi/frame).
  Future<List<Map<String, dynamic>>> fetchAdminFrames() async {
    return _fetchAdminList('frames', const [
      '/adminapi/frame',
      '/adminapi/frames',
    ]);
  }
}

class _AdminListCacheEntry {
  const _AdminListCacheEntry({required this.cachedAt, required this.items});

  final DateTime cachedAt;
  final List<Map<String, dynamic>> items;
}
