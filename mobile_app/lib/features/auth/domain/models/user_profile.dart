import 'package:panchayat_post/core/services/app_config_service.dart';

/// Represents a registered user account and profile in Panchayat Post.
class UserProfile {
  UserProfile({
    required this.userId,
    required this.fullName,
    required this.username,
    required this.passwordHash,
    required this.createdAt,
    this.displayName,
    this.profilePhotoUrl,
    this.villageCity,
    this.state,
    this.isProfileComplete = false,
    this.updatedAt,
    this.status = 'active',
    this.acceptedLegalVersion = '1.0',
    required this.acceptedLegalTimestamp,
    this.userCategory,
    this.userCategories = const [],
    this.customDetails,
    this.frameData,
    this.personalFrames = const [],
    this.uniqueId,
  });

  final String userId;
  final String fullName;
  final String username;
  final String passwordHash;
  final DateTime createdAt;
  final String? displayName;
  final String? profilePhotoUrl;
  final String? villageCity;
  final String? state;
  final bool isProfileComplete;
  final DateTime? updatedAt;
  final String status;
  final String acceptedLegalVersion;
  final DateTime acceptedLegalTimestamp;
  final String? userCategory;

  /// Multiple selected party/category keys (allowMultiple support)
  final List<String> userCategories;
  final Map<String, dynamic>? customDetails;
  final Map<String, dynamic>? frameData;
  final List<Map<String, dynamic>> personalFrames;

  /// Backend-assigned unique sequential ID like "001", "002", etc.
  final String? uniqueId;

  static String? resolvePrimaryPhotoUrl(
    Map<String, dynamic> userData, {
    Map<String, dynamic>? frameData,
    Map<String, dynamic>? customDetails,
    String? fallbackPhotoUrl,
  }) {
    String? readPhoto(dynamic value) {
      if (value is Map) {
        value = value['url'] ?? value['path'] ?? value['image'];
      }
      final photoUrl = value?.toString().trim();
      return photoUrl == null || photoUrl.isEmpty ? null : photoUrl;
    }

    bool isPlaceholder(String? photoUrl) =>
        photoUrl?.toLowerCase().contains('ui-avatars.com') == true;

    final candidates = <String?>[
      readPhoto(frameData?['userPhoto']),
      readPhoto(userData['profileImage']),
      readPhoto(userData['image']),
      readPhoto(userData['profilePhoto']),
      readPhoto(userData['photo']),
      readPhoto(customDetails?['photo']),
      readPhoto(customDetails?['left_side_photo']),
      readPhoto(customDetails?['leftSidePhoto']),
      readPhoto(fallbackPhotoUrl),
    ].where((s) => s != null && !isPlaceholder(s)).cast<String>().toList();

    for (final c in candidates) {
      if (!isLocalFileOrRawGallery(c)) return c;
    }
    return candidates.isNotEmpty ? candidates.first : null;
  }

  /// Returns `true` when [url] is an HTTP/HTTPS URL (excluding ui-avatars placeholders).
  static bool isRemoteMediaUrl(String? url) {
    if (url == null) return false;
    final trimmed = url.trim().toLowerCase();
    if (trimmed.isEmpty || trimmed.contains('ui-avatars.com')) return false;
    return trimmed.startsWith('http://') || trimmed.startsWith('https://');
  }

  /// Returns `true` when [url] is a temporary raw gallery upload (`file://`, device path,
  /// or un-cutout raster `data:image/jpeg`/`webp` base64) rather than a server cutout URL.
  static bool isLocalFileOrRawGallery(String? url) {
    if (url == null) return false;
    final trimmed = url.trim();
    if (trimmed.isEmpty) return false;
    final lower = trimmed.toLowerCase();
    if (lower.startsWith('http://') ||
        lower.startsWith('https://') ||
        lower.startsWith('assets/') ||
        lower.startsWith('/uploaded/') ||
        lower.startsWith('uploaded/')) {
      return false;
    }
    if (lower.startsWith('data:image/png')) {
      return false;
    }
    if (lower.startsWith('data:image/')) {
      return true;
    }
    return lower.startsWith('file://') ||
        lower.startsWith('/') ||
        RegExp(r'^[a-z]:[\\/]', caseSensitive: false).hasMatch(trimmed);
  }

  /// Replaces temporary raw gallery / data-URI values inside [map] when a remote
  /// server photo URL ([serverPhotoUrl]) is available.
  static Map<String, dynamic>? stripTemporaryRawPhotos(
    Map<String, dynamic>? map, {
    String? serverPhotoUrl,
  }) {
    if (map == null) return null;
    final out = Map<String, dynamic>.from(map);
    const photoKeys = [
      'photo',
      'userPhoto',
      'profilePhoto',
      'left_side_photo',
      'leftSidePhoto',
      'image',
    ];
    for (final key in photoKeys) {
      final val = out[key]?.toString();
      if (val != null && isLocalFileOrRawGallery(val)) {
        if (serverPhotoUrl != null && serverPhotoUrl.isNotEmpty) {
          out[key] = serverPhotoUrl;
        } else {
          out.remove(key);
        }
      }
    }
    return out;
  }

  /// Normalizes any stale loopback (`http://127.0.0.1:4000`, `http://localhost:4000`)
  /// or relative `/uploaded/...` URLs inside [map] to the active API base origin.
  static Map<String, dynamic>? normalizeMediaMap(
    Map<String, dynamic>? map, {
    String? baseUrlOverride,
  }) {
    if (map == null) return null;

    dynamic normalizeValue(dynamic value) {
      if (value is String) {
        final trimmed = value.trim();
        if (trimmed.isEmpty) return value;
        final lower = trimmed.toLowerCase();
        final looksLikeMediaUrl =
            lower.startsWith('http://127.0.0.1') ||
            lower.startsWith('https://127.0.0.1') ||
            lower.startsWith('http://localhost') ||
            lower.startsWith('https://localhost') ||
            lower.startsWith('http://10.0.2.2') ||
            lower.startsWith('http://[::1]') ||
            lower.startsWith('/uploaded/') ||
            lower.startsWith('uploaded/');
        if (looksLikeMediaUrl) {
          return AppConfigService.instance.resolveMediaUrl(
            trimmed,
            baseUrlOverride: baseUrlOverride,
          );
        }
        return value;
      }
      if (value is List) {
        return value.map(normalizeValue).toList();
      }
      if (value is Map) {
        final out = <String, dynamic>{};
        value.forEach((k, v) {
          out[k.toString()] = normalizeValue(v);
        });
        return out;
      }
      return value;
    }

    final normalized = <String, dynamic>{};
    map.forEach((key, value) {
      normalized[key] = normalizeValue(value);
    });
    return normalized;
  }

  static String? _lookupMapString(
    Map<String, dynamic>? source,
    List<String> candidateKeys,
  ) {
    if (source == null || source.isEmpty) return null;

    String formatVal(dynamic raw) {
      if (raw == null) return '';
      if (raw is Map) {
        final inner = raw['url'] ?? raw['path'] ?? raw['image'];
        if (inner != null) return inner.toString().trim();
      }
      if (raw is List) {
        return raw
            .map((e) => e?.toString().trim() ?? '')
            .where((s) => s.isNotEmpty)
            .join(', ');
      }
      return raw.toString().trim();
    }

    for (final key in candidateKeys) {
      final direct = formatVal(source[key]);
      if (direct.isNotEmpty) return direct;
    }
    final normalizedMap = <String, String>{};
    for (final entry in source.entries) {
      final val = formatVal(entry.value);
      if (val.isNotEmpty) {
        normalizedMap[entry.key.toLowerCase().replaceAll(
              RegExp(r'[^a-z0-9]'),
              '',
            )] =
            val;
      }
    }
    for (final key in candidateKeys) {
      final norm = key.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
      final found = normalizedMap[norm];
      if (found != null && found.isNotEmpty) return found;
    }
    return null;
  }

  /// Looks up a non-empty string value across [customDetails] and [frameData].
  /// Joins List values (e.g. from multi_select fields) with ", ".
  String? getDetailString(List<String> candidateKeys) {
    return _lookupMapString(customDetails, candidateKeys) ??
        _lookupMapString(frameData, candidateKeys);
  }

  /// Looks up a text value preferring [frameData] then [customDetails].
  String? getFrameOrDetailString(List<String> candidateKeys) {
    return _lookupMapString(frameData, candidateKeys) ??
        _lookupMapString(customDetails, candidateKeys);
  }

  static bool _isPlaceholderPhoto(String? url) {
    if (url == null || url.trim().isEmpty) return true;
    return url.toLowerCase().contains('ui-avatars.com');
  }

  String? _normalizeResolvedPhoto(String? raw) {
    if (_isPlaceholderPhoto(raw)) return null;
    final trimmed = raw!.trim();
    if (trimmed.startsWith('data:') ||
        trimmed.startsWith('assets/') ||
        isLocalFileOrRawGallery(trimmed)) {
      return trimmed;
    }
    return AppConfigService.instance.resolveMediaUrl(trimmed);
  }

  String? get effectiveProfilePhotoUrl =>
      resolveRegionImageUrl('userPhoto') ??
      _normalizeResolvedPhoto(profilePhotoUrl);

  /// Resolves an image region's URL in strict priority order:
  /// 1. `frameData[variableName]` (and stripped `customDetails.<key>`)
  /// 2. `frameData['userPhoto']`
  /// 3. `profileImage` (`profilePhotoUrl`)
  /// 4. `customDetails[variableName]` / `customDetails['photo']`
  /// Always prefers a remote `http://` / `https://` cutout PNG URL over
  /// local raw gallery paths (`file://`, device paths, or raw JPEG base64).
  String? resolveRegionImageUrl(String variableName) {
    final trimmedVar = variableName.trim();
    final strippedVar = trimmedVar.toLowerCase().startsWith('customdetails.')
        ? trimmedVar.substring('customDetails.'.length).trim()
        : trimmedVar;
    final lowerVar = strippedVar.toLowerCase();

    final candidateKeys = <String>[
      if (trimmedVar.isNotEmpty) trimmedVar,
      if (strippedVar.isNotEmpty && strippedVar != trimmedVar) strippedVar,
    ];

    String? pickBestCandidate(List<String?> rawCandidates) {
      final normalized = <String>[];
      for (final raw in rawCandidates) {
        final item = _normalizeResolvedPhoto(raw);
        if (item != null && item.isNotEmpty) {
          normalized.add(item);
        }
      }
      if (normalized.isEmpty) return null;

      // Preserve strict priority order (frameData[var] -> frameData['userPhoto'] ->
      // profileImage -> customDetails) while skipping temporary raw gallery files / data URIs
      // whenever any non-raw server URL or PNG cutout is available.
      for (final c in normalized) {
        if (!isLocalFileOrRawGallery(c)) {
          return c;
        }
      }
      return normalized.first;
    }

    final isRightSlot = lowerVar.contains('right');
    final isLogoOrSymbol =
        lowerVar.contains('logo') ||
        lowerVar.contains('panchayat') ||
        lowerVar.contains('symbol') ||
        lowerVar.contains('party') ||
        lowerVar.contains('election');

    if (isRightSlot) {
      return pickBestCandidate([
        _lookupMapString(frameData, candidateKeys),
        _lookupMapString(frameData, const [
          'right_side_photo',
          'rightSidePhoto',
          'right_photo',
          'rightPhoto',
        ]),
        _lookupMapString(customDetails, candidateKeys),
        _lookupMapString(customDetails, const [
          'right_side_photo',
          'rightSidePhoto',
          'right_photo',
          'rightPhoto',
          'party_logo',
          'partyLogo',
        ]),
        _lookupMapString(frameData, const ['userPhoto']),
        profilePhotoUrl,
      ]);
    }

    if (isLogoOrSymbol) {
      return pickBestCandidate([
        _lookupMapString(frameData, candidateKeys),
        _lookupMapString(frameData, const [
          'party_logo',
          'partyLogo',
          'logo',
          'symbol',
        ]),
        _lookupMapString(customDetails, candidateKeys),
        _lookupMapString(customDetails, const [
          'party_logo',
          'partyLogo',
          'logo',
          'symbol',
        ]),
      ]);
    }

    // Standard primary / category photo resolution order:
    // frameData[variableName] -> frameData['userPhoto'] -> profileImage -> customDetails
    return pickBestCandidate([
      if (candidateKeys.isNotEmpty) _lookupMapString(frameData, candidateKeys),
      _lookupMapString(frameData, const ['userPhoto']),
      profilePhotoUrl,
      if (candidateKeys.isNotEmpty)
        _lookupMapString(customDetails, candidateKeys),
      _lookupMapString(customDetails, const [
        'photo',
        'left_side_photo',
        'leftSidePhoto',
        'left_photo',
        'leftPhoto',
        'userPhoto',
      ]),
    ]);
  }

  String? get leftSidePhotoUrl => resolveRegionImageUrl('left_side_photo');

  String? get rightSidePhotoUrl => _normalizeResolvedPhoto(
    getFrameOrDetailString(const [
      'right_side_photo',
      'rightSidePhoto',
      'right_photo',
      'rightPhoto',
      'party_logo',
      'partyLogo',
    ]),
  );

  String? get partyLogoUrl => _normalizeResolvedPhoto(
    getFrameOrDetailString(const ['party_logo', 'partyLogo', 'logo']),
  );

  String? get postTitle => getFrameOrDetailString(const [
    'post',
    'designation',
    'role',
    'postTitle',
  ]);

  String? get taluka =>
      getFrameOrDetailString(const ['taluka', 'taluko', 'tehsil', 'block']);

  String? get district {
    final fromMap = getFrameOrDetailString(const [
      'district',
      'jilla',
      'zilla',
    ]);
    if (fromMap != null && fromMap.isNotEmpty) return fromMap;
    return state?.trim().isNotEmpty == true ? state!.trim() : null;
  }

  String? get effectiveVillage {
    if (villageCity != null && villageCity!.trim().isNotEmpty) {
      return villageCity!.trim();
    }
    return getFrameOrDetailString(const [
      'village',
      'panchayat',
      'gram',
      'city',
    ]);
  }

  /// Effective display name falling back to full name or username.
  String get effectiveDisplayName {
    if (fullName.trim().isNotEmpty) {
      return fullName.trim();
    }
    final frameName = getFrameOrDetailString(const ['userName', 'name']);
    if (frameName != null && frameName.trim().isNotEmpty) {
      return frameName.trim();
    }
    if (displayName != null && displayName!.trim().isNotEmpty) {
      return displayName!.trim();
    }
    return username;
  }

  /// Normalizes a phone number by stripping any leading `+91`, `91` (when
  /// total digits > 10), or leading `0`, returning the local 10-digit number
  /// (e.g. `8140476677`).
  static String normalizeLocalPhone(String? raw) {
    if (raw == null) return '';
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return '';
    var digits = trimmed.replaceAll(RegExp(r'\D'), '');
    if (digits.isEmpty) return trimmed;
    if (digits.length > 10 && digits.startsWith('91')) {
      digits = digits.substring(2);
    }
    while (digits.length > 10 && digits.startsWith('0')) {
      digits = digits.substring(1);
    }
    if (digits.length > 10 && digits.startsWith('91')) {
      digits = digits.substring(2);
    }
    return digits;
  }

  /// Normalizes phone-like keys (`mobile`, `phone`, `whatsapp`, `contact`,
  /// `number`) inside [map] using [normalizeLocalPhone].
  static Map<String, dynamic>? normalizePhoneFieldsInMap(
    Map<String, dynamic>? map,
  ) {
    if (map == null) return null;
    final out = Map<String, dynamic>.from(map);
    for (final entry in out.entries.toList()) {
      final k = entry.key.toLowerCase();
      final isPhoneKey =
          k.contains('mobile') ||
          k.contains('phone') ||
          k.contains('whatsapp') ||
          k == 'contact' ||
          k == 'contactnumber' ||
          k == 'number';
      if (isPhoneKey && entry.value is String) {
        final normalized = normalizeLocalPhone(entry.value as String);
        if (normalized.isNotEmpty) {
          out[entry.key] = normalized;
        }
      }
    }
    return out;
  }

  /// Resolves the user's real mobile number without country code (`+91`),
  /// preferring explicit mobile/phone fields from [frameData] or [customDetails]
  /// before falling back to a phone-like [username].
  String? get effectiveMobile {
    final fromDetails = getFrameOrDetailString(const [
      'mobile',
      'mobileNumber',
      'mobile_number',
      'phone',
      'phoneNumber',
      'phone_number',
      'whatsapp',
      'whatsappNumber',
      'contactNumber',
      'contact',
      'number',
    ]);
    final cleanUsername = username.trim();
    final usernameDigits = cleanUsername.replaceAll(RegExp(r'[\s\-\+]'), '');
    final usernameLooksLikePhone = RegExp(r'^(0|91)?\d{10}$')
        .hasMatch(usernameDigits);

    final raw = (fromDetails != null && fromDetails.trim().isNotEmpty)
        ? fromDetails.trim()
        : (usernameLooksLikePhone ? cleanUsername : '');
    if (raw.isEmpty) return null;

    final normalized = normalizeLocalPhone(raw);
    return normalized.isNotEmpty ? normalized : raw;
  }

  UserProfile copyWith({
    String? userId,
    String? fullName,
    String? username,
    String? passwordHash,
    DateTime? createdAt,
    String? displayName,
    String? profilePhotoUrl,
    String? villageCity,
    String? state,
    bool? isProfileComplete,
    DateTime? updatedAt,
    String? status,
    String? acceptedLegalVersion,
    DateTime? acceptedLegalTimestamp,
    String? userCategory,
    List<String>? userCategories,
    Map<String, dynamic>? customDetails,
    Map<String, dynamic>? frameData,
    List<Map<String, dynamic>>? personalFrames,
    String? uniqueId,
  }) {
    return UserProfile(
      userId: userId ?? this.userId,
      fullName: fullName ?? this.fullName,
      username: username ?? this.username,
      passwordHash: passwordHash ?? this.passwordHash,
      createdAt: createdAt ?? this.createdAt,
      displayName: displayName ?? this.displayName,
      profilePhotoUrl: profilePhotoUrl ?? this.profilePhotoUrl,
      villageCity: villageCity ?? this.villageCity,
      state: state ?? this.state,
      isProfileComplete: isProfileComplete ?? this.isProfileComplete,
      updatedAt: updatedAt ?? this.updatedAt,
      status: status ?? this.status,
      acceptedLegalVersion: acceptedLegalVersion ?? this.acceptedLegalVersion,
      acceptedLegalTimestamp:
          acceptedLegalTimestamp ?? this.acceptedLegalTimestamp,
      userCategory: userCategory ?? this.userCategory,
      userCategories: userCategories ?? this.userCategories,
      customDetails: customDetails ?? this.customDetails,
      frameData: frameData ?? this.frameData,
      personalFrames: personalFrames ?? this.personalFrames,
      uniqueId: uniqueId ?? this.uniqueId,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'userId': userId,
      'fullName': fullName,
      'username': username,
      'passwordHash': passwordHash,
      'createdAt': createdAt.toIso8601String(),
      'displayName': displayName,
      'profilePhotoUrl': profilePhotoUrl,
      'villageCity': villageCity,
      'state': state,
      'isProfileComplete': isProfileComplete,
      'updatedAt': updatedAt?.toIso8601String(),
      'status': status,
      'acceptedLegalVersion': acceptedLegalVersion,
      'acceptedLegalTimestamp': acceptedLegalTimestamp.toIso8601String(),
      'userCategory': userCategory,
      'userCategories': userCategories,
      'customDetails': customDetails,
      'frameData': frameData,
      'personalFrames': personalFrames,
      'uniqueId': uniqueId,
    };
  }

  factory UserProfile.fromJson(Map<String, dynamic> json) {
    final rawDetails = json['customDetails'];
    final rawFrameData = json['frameData'];
    final rawPersonal = json['personalFrames'];
    final parsedPersonal = <Map<String, dynamic>>[];
    if (rawPersonal is List) {
      for (final item in rawPersonal) {
        if (item is Map) {
          parsedPersonal.add(
            normalizeMediaMap(Map<String, dynamic>.from(item))!,
          );
        }
      }
    }
    final rawCats = json['userCategories'];
    final parsedCats = <String>[];
    if (rawCats is List) {
      for (final c in rawCats) {
        final s = c?.toString().trim() ?? '';
        if (s.isNotEmpty) parsedCats.add(s);
      }
    }
    final rawPhoto = json['profilePhotoUrl'] as String?;
    final normalizedPhoto =
        (rawPhoto != null &&
            rawPhoto.trim().isNotEmpty &&
            !rawPhoto.startsWith('data:'))
        ? AppConfigService.instance.resolveMediaUrl(rawPhoto)
        : rawPhoto;
    return UserProfile(
      userId: json['userId'] as String,
      fullName: json['fullName'] as String,
      username: json['username'] as String,
      passwordHash: json['passwordHash'] as String,
      createdAt: DateTime.parse(json['createdAt'] as String),
      displayName: json['displayName'] as String?,
      profilePhotoUrl: normalizedPhoto,
      villageCity: json['villageCity'] as String?,
      state: json['state'] as String?,
      isProfileComplete: (json['isProfileComplete'] as bool?) ?? false,
      updatedAt: json['updatedAt'] != null
          ? DateTime.parse(json['updatedAt'] as String)
          : null,
      status: (json['status'] as String?) ?? 'active',
      acceptedLegalVersion: (json['acceptedLegalVersion'] as String?) ?? '1.0',
      acceptedLegalTimestamp: DateTime.parse(
        json['acceptedLegalTimestamp'] as String,
      ),
      userCategory: json['userCategory'] as String?,
      userCategories: parsedCats,
      customDetails: rawDetails is Map
          ? normalizeMediaMap(Map<String, dynamic>.from(rawDetails))
          : null,
      frameData: rawFrameData is Map
          ? normalizeMediaMap(Map<String, dynamic>.from(rawFrameData))
          : null,
      personalFrames: parsedPersonal,
      uniqueId: json['uniqueId']?.toString(),
    );
  }
}
