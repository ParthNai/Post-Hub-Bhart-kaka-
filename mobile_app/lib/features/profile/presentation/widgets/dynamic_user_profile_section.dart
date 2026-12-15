import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';
import 'package:panchayat_post/core/services/app_config_service.dart';
import 'package:panchayat_post/features/auth/data/auth_service.dart';
import 'package:panchayat_post/features/auth/domain/models/user_form_schema.dart';
import 'package:panchayat_post/features/auth/domain/models/user_profile.dart';
import 'package:panchayat_post/features/editor/presentation/widgets/poster_frame_overlay.dart';

const _kBgSurface = Color(0xFFFFFFFF);
const _kPrimary = Color(0xFF7654C8);
const _kPrimaryLight = Color(0xFFEEE8FA);
const _kTextPrimary = Color(0xFF252238);
const _kTextSecondary = Color(0xFF858194);
const _kBorder = Color(0xFFECEAF0);
const _kGreen = Color(0xFF16A34A);
const _kRed = Color(0xFFEF4444);

typedef ProfileImagePickerCallback =
    Future<({Uint8List bytes, String fileName})?> Function(ImageSource source);

/// Resolves an image string (`/uploaded/...`, `http...`, or `data:image/...`)
/// and renders a clean thumbnail widget.
class DynamicMediaImage extends StatelessWidget {
  const DynamicMediaImage({
    super.key,
    required this.source,
    this.width = 72.0,
    this.height = 72.0,
    this.fit = BoxFit.cover,
    this.borderRadius = 12.0,
    this.fallback,
  });

  final String source;
  final double width;
  final double height;
  final BoxFit fit;
  final double borderRadius;
  final Widget? fallback;

  @override
  Widget build(BuildContext context) {
    final trimmed = source.trim();
    if (trimmed.isEmpty) {
      return fallback ?? _defaultPlaceholder();
    }

    Widget image;
    if (trimmed.startsWith('data:')) {
      final comma = trimmed.indexOf(',');
      Uint8List bytes = Uint8List(0);
      if (comma > 0 && comma < trimmed.length - 1) {
        try {
          bytes = base64Decode(trimmed.substring(comma + 1));
        } catch (_) {}
      }
      if (bytes.isEmpty) return fallback ?? _defaultPlaceholder();
      image = Image.memory(
        bytes,
        width: width,
        height: height,
        fit: fit,
        errorBuilder: (_, _, _) => fallback ?? _defaultPlaceholder(),
      );
    } else if (trimmed.startsWith('assets/')) {
      image = Image.asset(
        trimmed,
        width: width,
        height: height,
        fit: fit,
        errorBuilder: (_, _, _) => fallback ?? _defaultPlaceholder(),
      );
    } else {
      final resolvedUrl = AppConfigService.instance.resolveMediaUrl(trimmed);
      image = Image.network(
        resolvedUrl,
        width: width,
        height: height,
        fit: fit,
        errorBuilder: (_, _, _) => fallback ?? _defaultPlaceholder(),
      );
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(borderRadius),
      child: SizedBox(width: width, height: height, child: image),
    );
  }

  Widget _defaultPlaceholder() {
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: _kPrimaryLight,
        borderRadius: BorderRadius.circular(borderRadius),
      ),
      alignment: Alignment.center,
      child: const Icon(Icons.image_outlined, color: _kPrimary, size: 24.0),
    );
  }
}

/// Top card used on Settings (or standalone profile view) showing Photo, Name,
/// Mobile, `#uniqueId`, and an Edit button.
class DynamicUserOverviewCard extends StatelessWidget {
  const DynamicUserOverviewCard({
    super.key,
    required this.user,
    required this.onEditPressed,
    this.onChangePhotoPressed,
    this.isUploadingPhoto = false,
    this.editButtonKey,
  });

  final UserProfile? user;
  final VoidCallback onEditPressed;
  final VoidCallback? onChangePhotoPressed;
  final bool isUploadingPhoto;
  final Key? editButtonKey;

  @override
  Widget build(BuildContext context) {
    final name = user?.fullName.trim().isNotEmpty == true
        ? user!.fullName.trim()
        : (user?.effectiveDisplayName ?? 'Guest User');
    final mobile = user?.effectiveMobile ?? '—';
    final uniqueId = user?.uniqueId?.trim() ?? '';
    final photoUrl = user?.profilePhotoUrl?.trim() ?? '';

    return Container(
      key: const ValueKey('settings_user_overview_card'),
      margin: const EdgeInsets.symmetric(horizontal: 16.0),
      padding: const EdgeInsets.all(16.0),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFFF3EDFF), Color(0xFFEEE8FA)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(18.0),
        border: Border.all(color: _kBorder),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          GestureDetector(
            key: const ValueKey('settings_change_photo_btn'),
            onTap: isUploadingPhoto ? null : onChangePhotoPressed,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                CircleAvatar(
                  radius: 32.0,
                  backgroundColor: _kPrimaryLight,
                  child: ClipOval(
                    child: SizedBox(
                      width: 64.0,
                      height: 64.0,
                      child: photoUrl.isNotEmpty
                          ? DynamicMediaImage(
                              source: photoUrl,
                              width: 64.0,
                              height: 64.0,
                              borderRadius: 32.0,
                              fallback: _InitialsAvatar(name: name),
                            )
                          : _InitialsAvatar(name: name),
                    ),
                  ),
                ),
                if (onChangePhotoPressed != null)
                  Positioned(
                    right: -2.0,
                    bottom: -2.0,
                    child: Container(
                      width: 24.0,
                      height: 24.0,
                      decoration: BoxDecoration(
                        color: _kPrimary,
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white, width: 2.0),
                      ),
                      child: isUploadingPhoto
                          ? const Padding(
                              padding: EdgeInsets.all(4.0),
                              child: CircularProgressIndicator(
                                strokeWidth: 2.0,
                                color: Colors.white,
                              ),
                            )
                          : const Icon(
                              Icons.camera_alt_rounded,
                              size: 12.0,
                              color: Colors.white,
                            ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 14.0),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  key: const ValueKey('settings_user_name'),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 16.0,
                    fontWeight: FontWeight.w800,
                    color: _kTextPrimary,
                  ),
                ),
                const SizedBox(height: 3.0),
                Text(
                  mobile,
                  key: const ValueKey('settings_user_mobile'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12.5,
                    color: _kTextSecondary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (uniqueId.isNotEmpty) ...[
                  const SizedBox(height: 5.0),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8.0,
                      vertical: 2.5,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(12.0),
                      border: Border.all(color: _kPrimary, width: 0.9),
                    ),
                    child: Text(
                      '#$uniqueId',
                      key: const ValueKey('settings_user_unique_id'),
                      style: const TextStyle(
                        fontSize: 11.0,
                        fontWeight: FontWeight.w800,
                        color: _kPrimary,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 8.0),
          ElevatedButton.icon(
            key: editButtonKey ?? const ValueKey('settings_dynamic_edit_btn'),
            style: ElevatedButton.styleFrom(
              backgroundColor: _kPrimary,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(
                horizontal: 12.0,
                vertical: 8.0,
              ),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12.0),
              ),
              elevation: 0,
            ),
            onPressed: user == null ? null : onEditPressed,
            icon: const Icon(Icons.edit_outlined, size: 15.0),
            label: const Text(
              'Edit',
              style: TextStyle(fontSize: 12.0, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }
}

class _InitialsAvatar extends StatelessWidget {
  const _InitialsAvatar({required this.name});
  final String name;

  @override
  Widget build(BuildContext context) {
    final initials = name
        .trim()
        .split(' ')
        .where((p) => p.isNotEmpty)
        .map((p) => p[0].toUpperCase())
        .take(2)
        .join();
    return Container(
      color: _kPrimaryLight,
      alignment: Alignment.center,
      child: Text(
        initials.isEmpty ? '?' : initials,
        style: const TextStyle(
          fontSize: 20.0,
          fontWeight: FontWeight.w800,
          color: _kPrimary,
        ),
      ),
    );
  }
}

/// Renders all admin-configured `UserFormSchema` details (categories/parties,
/// shared fields, category fields, image thumbnails, multi_select chips, and any
/// extra non-empty `customDetails` keys) + Edit Profile trigger.
class DynamicUserDetailsSection extends StatelessWidget {
  const DynamicUserDetailsSection({
    super.key,
    required this.sectionKey,
    required this.title,
    required this.user,
    required this.userForm,
    required this.onEditPressed,
    this.editButtonKey,
    this.fallbackMobileLabel = 'Mobile Number',
    this.fallbackEmailLabel = 'Email Address',
    this.fallbackVillageLabel = 'Village / City',
    this.fallbackDistrictLabel = 'District',
    this.fallbackNameLabel = 'Full Name',
  });

  final Key sectionKey;
  final String title;
  final UserProfile? user;
  final UserFormSchema? userForm;
  final VoidCallback onEditPressed;
  final Key? editButtonKey;
  final String fallbackMobileLabel;
  final String fallbackEmailLabel;
  final String fallbackVillageLabel;
  final String fallbackDistrictLabel;
  final String fallbackNameLabel;

  @override
  Widget build(BuildContext context) {
    final schema = userForm;
    final currentUser = user;
    final customDetails =
        currentUser?.customDetails ?? const <String, dynamic>{};

    final selectedCategoryKeys = <String>[
      ...?currentUser?.userCategories,
      if ((currentUser?.userCategories.isEmpty ?? true) &&
          (currentUser?.userCategory?.trim().isNotEmpty ?? false))
        currentUser!.userCategory!.trim(),
    ];

    final rows = <Widget>[];
    final handledKeys = <String>{};

    if (schema != null && schema.enabled) {
      // 1. Category / Party answer
      final catLabel = schema.resolvedCategoryLabel;
      final resolvedCategoryLabels = selectedCategoryKeys
          .map(schema.resolveCategoryOptionLabel)
          .where((l) => l.isNotEmpty)
          .toList();
      rows.add(
        _DetailFieldBlock(
          fieldKey: 'userCategory',
          label: catLabel,
          type: 'multi_select',
          value: resolvedCategoryLabels,
        ),
      );

      // 2. Shared fields + selected category fields (deduplicated by field.key)
      final activeFields = schema.collectFieldsForCategories(
        selectedCategoryKeys,
      );
      for (final field in activeFields) {
        handledKeys.add(field.key);
        final val = _lookupFieldValue(currentUser, field.key);
        rows.add(
          _DetailFieldBlock(
            fieldKey: field.key,
            label: field.label,
            type: field.type,
            value: val,
          ),
        );
      }
    } else {
      // Offline / no-form fallback preserving standard info rows
      final name = currentUser?.effectiveDisplayName ?? '—';
      final mobile = currentUser?.effectiveMobile ?? '—';
      final emailFromProfile = currentUser?.getFrameOrDetailString(const [
        'email',
        'emailAddress',
      ]);
      final email = (emailFromProfile != null && emailFromProfile.isNotEmpty)
          ? emailFromProfile
          : (currentUser?.username.trim().isNotEmpty == true
                ? '${currentUser!.username.trim()}@panchayatpost.in'
                : '—');
      final village = currentUser?.villageCity ?? '—';
      final district = currentUser?.state ?? '—';

      rows.addAll([
        _DetailFieldBlock(label: fallbackNameLabel, type: 'text', value: name),
        _DetailFieldBlock(
          label: fallbackMobileLabel,
          type: 'phone',
          value: mobile,
        ),
        _DetailFieldBlock(
          label: fallbackEmailLabel,
          type: 'email',
          value: email,
        ),
        _DetailFieldBlock(
          label: fallbackVillageLabel,
          type: 'text',
          value: village,
        ),
        _DetailFieldBlock(
          label: fallbackDistrictLabel,
          type: 'text',
          value: district,
        ),
      ]);
      if (selectedCategoryKeys.isNotEmpty) {
        rows.add(
          _DetailFieldBlock(
            fieldKey: 'userCategory',
            label: 'Category / Party',
            type: 'multi_select',
            value: selectedCategoryKeys,
          ),
        );
      }
      handledKeys.addAll(const {
        'email',
        'emailAddress',
        'village',
        'district',
      });
    }

    // 3. Extra non-empty keys in customDetails not covered by configured fields
    for (final entry in customDetails.entries) {
      if (handledKeys.contains(entry.key)) continue;
      if (!_hasNonEmptyValue(entry.value)) continue;
      final inferredType = entry.value is List
          ? 'multi_select'
          : (_looksLikeImageValue(entry.key, entry.value) ? 'image' : 'text');
      rows.add(
        _DetailFieldBlock(
          fieldKey: entry.key,
          label: _humanizeKey(entry.key),
          type: inferredType,
          value: entry.value,
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16.0),
      child: Container(
        key: sectionKey,
        decoration: BoxDecoration(
          color: _kBgSurface,
          borderRadius: BorderRadius.circular(16.0),
          border: Border.all(color: _kBorder),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.03),
              blurRadius: 8,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16.0, 12.0, 12.0, 10.0),
              child: Row(
                children: [
                  Container(
                    width: 3.5,
                    height: 18.0,
                    decoration: BoxDecoration(
                      color: _kPrimary,
                      borderRadius: BorderRadius.circular(2.0),
                    ),
                  ),
                  const SizedBox(width: 10.0),
                  Expanded(
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 15.0,
                        fontWeight: FontWeight.w800,
                        color: _kTextPrimary,
                      ),
                    ),
                  ),
                  TextButton.icon(
                    key: editButtonKey,
                    onPressed: currentUser == null ? null : onEditPressed,
                    icon: const Icon(Icons.edit_outlined, size: 15.0),
                    label: const Text(
                      'Edit',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const Divider(height: 1, color: _kBorder),
            for (var i = 0; i < rows.length; i++) ...[
              rows[i],
              if (i < rows.length - 1)
                const Divider(height: 1, indent: 16.0, color: _kBorder),
            ],
          ],
        ),
      ),
    );
  }

  static dynamic _lookupFieldValue(UserProfile? user, String key) {
    if (user == null) return null;
    final custom = user.customDetails;
    if (custom != null && custom.containsKey(key)) {
      return custom[key];
    }
    switch (key) {
      case 'name':
      case 'fullName':
        return user.fullName;
      case 'mobile':
      case 'phone':
        return user.effectiveMobile;
      case 'village':
        return user.villageCity;
      case 'district':
        return user.state;
    }
    return null;
  }

  static bool _hasNonEmptyValue(dynamic val) {
    if (val == null) return false;
    if (val is List) {
      return val.any((e) => (e?.toString().trim() ?? '').isNotEmpty);
    }
    return val.toString().trim().isNotEmpty;
  }

  static bool _looksLikeImageValue(String key, dynamic val) {
    final s = val?.toString().trim().toLowerCase() ?? '';
    if (s.startsWith('data:image/')) return true;
    if (s.startsWith('/uploaded/') ||
        s.endsWith('.png') ||
        s.endsWith('.jpg') ||
        s.endsWith('.jpeg') ||
        s.endsWith('.webp')) {
      return true;
    }
    final k = key.toLowerCase();
    return (k.contains('photo') || k.contains('image') || k.contains('logo')) &&
        (s.startsWith('http://') || s.startsWith('https://'));
  }

  static String _humanizeKey(String raw) {
    final spaced = raw
        .replaceAll('_', ' ')
        .replaceAllMapped(
          RegExp(r'([a-z])([A-Z])'),
          (m) => '${m.group(1)} ${m.group(2)}',
        )
        .trim();
    if (spaced.isEmpty) return raw;
    return spaced
        .split(RegExp(r'\s+'))
        .map((w) => w.isEmpty ? '' : '${w[0].toUpperCase()}${w.substring(1)}')
        .join(' ');
  }
}

class _DetailFieldBlock extends StatelessWidget {
  const _DetailFieldBlock({
    this.fieldKey,
    required this.label,
    required this.type,
    required this.value,
  });

  final String? fieldKey;
  final String label;
  final String type;
  final dynamic value;

  @override
  Widget build(BuildContext context) {
    final rawValue = value;
    final isList = type == 'multi_select' || rawValue is List;
    final List<String> listItems = rawValue is List
        ? rawValue
              .map<String>((e) => e?.toString().trim() ?? '')
              .where((s) => s.isNotEmpty)
              .toList()
        : (rawValue is String &&
                  rawValue.trim().isNotEmpty &&
                  type == 'multi_select'
              ? rawValue
                    .split(',')
                    .map<String>((s) => s.trim())
                    .where((s) => s.isNotEmpty)
                    .toList()
              : const <String>[]);
    final textValue = rawValue is List
        ? ''
        : (rawValue?.toString().trim() ?? '');

    Widget content;
    if (type == 'image') {
      if (textValue.isEmpty) {
        content = const Text(
          'Not provided',
          style: TextStyle(fontSize: 13.0, color: _kTextSecondary),
        );
      } else {
        content = DynamicMediaImage(
          key: fieldKey != null ? ValueKey('detail_img_$fieldKey') : null,
          source: textValue,
          width: 84.0,
          height: 84.0,
          borderRadius: 12.0,
        );
      }
    } else if (isList) {
      if (listItems.isEmpty) {
        content = const Text(
          'Not provided',
          style: TextStyle(fontSize: 13.0, color: _kTextSecondary),
        );
      } else {
        content = Wrap(
          spacing: 6.0,
          runSpacing: 6.0,
          children: listItems
              .map(
                (item) => Chip(
                  label: Text(
                    item,
                    style: const TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: _kPrimary,
                    ),
                  ),
                  backgroundColor: _kPrimaryLight,
                  side: BorderSide.none,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  visualDensity: VisualDensity.compact,
                ),
              )
              .toList(),
        );
      }
    } else {
      content = Text(
        textValue.isEmpty ? 'Not provided' : textValue,
        style: TextStyle(
          fontSize: 13.5,
          fontWeight: textValue.isEmpty ? FontWeight.w500 : FontWeight.w600,
          color: textValue.isEmpty ? _kTextSecondary : _kTextPrimary,
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 11.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(
              fontSize: 11.5,
              color: _kTextSecondary,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 5.0),
          content,
        ],
      ),
    );
  }
}

/// Opens a full dynamic editor sheet for [user] driven by [userForm] and
/// submits updates to `POST /api/user/updateprofile`, then refreshes `GET /api/details`.
Future<UserProfile?> showEditDynamicProfileSheet({
  required BuildContext context,
  required UserProfile user,
  required UserFormSchema? userForm,
  required AuthService authService,
  ProfileImagePickerCallback? pickImage,
}) {
  return showModalBottomSheet<UserProfile>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(22.0)),
    ),
    builder: (ctx) => _EditDynamicProfileSheet(
      user: user,
      userForm: userForm,
      authService: authService,
      pickImage: pickImage,
    ),
  );
}

class _EditDynamicProfileSheet extends StatefulWidget {
  const _EditDynamicProfileSheet({
    required this.user,
    required this.userForm,
    required this.authService,
    this.pickImage,
  });

  final UserProfile user;
  final UserFormSchema? userForm;
  final AuthService authService;
  final ProfileImagePickerCallback? pickImage;

  @override
  State<_EditDynamicProfileSheet> createState() =>
      _EditDynamicProfileSheetState();
}

class _EditDynamicProfileSheetState extends State<_EditDynamicProfileSheet> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameController;
  late final TextEditingController _mobileController;
  late final TextEditingController _designationController;
  final Map<String, TextEditingController> _fieldControllers = {};
  final Map<String, String> _selectValues = {};
  final Map<String, List<String>> _multiSelectValues = {};
  final Map<String, TextEditingController> _multiOtherControllers = {};
  final Map<String, String> _imageValues = {};

  late List<String> _selectedCategories;
  String? _editedProfilePhoto;
  String? _editedLogo;
  bool _isSaving = false;
  String? _submitError;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.user.fullName);
    _mobileController = TextEditingController(
      text: widget.user.effectiveMobile ?? '',
    );
    _designationController = TextEditingController(
      text: widget.user.postTitle ?? '',
    );
    _editedProfilePhoto = widget.user.profilePhotoUrl;
    _editedLogo = widget.user.partyLogoUrl;

    _selectedCategories = <String>[
      ...widget.user.userCategories,
      if (widget.user.userCategories.isEmpty &&
          (widget.user.userCategory?.trim().isNotEmpty ?? false))
        widget.user.userCategory!.trim(),
    ];

    final schema = widget.userForm;
    final custom = widget.user.customDetails ?? const <String, dynamic>{};

    if (schema != null && schema.enabled) {
      // Pre-initialize controllers for all possible fields across shared + all categories
      // so toggling categories in the sheet preserves/displays values seamlessly.
      final allDefs = <UserFormFieldDef>[
        ...schema.fields,
        for (final c in schema.categories) ...c.fields,
      ];
      for (final def in allDefs) {
        final raw = custom[def.key];
        _initFieldState(def, raw);
      }
    }
  }

  void _initFieldState(UserFormFieldDef field, dynamic raw) {
    if (field.type == 'image') {
      final str = raw?.toString().trim() ?? '';
      if (str.isNotEmpty) _imageValues[field.key] = str;
    } else if (field.type == 'multi_select') {
      final List<String> list = raw is List
          ? raw
                .map<String>((e) => e?.toString().trim() ?? '')
                .where((s) => s.isNotEmpty)
                .toList()
          : (raw is String && raw.trim().isNotEmpty
                ? raw
                      .split(',')
                      .map<String>((s) => s.trim())
                      .where((s) => s.isNotEmpty)
                      .toList()
                : <String>[]);
      final known = <String>[];
      final extras = <String>[];
      for (final item in list) {
        if (field.options.contains(item)) {
          known.add(item);
        } else {
          extras.add(item);
        }
      }
      _multiSelectValues[field.key] = known;
      if (extras.isNotEmpty) {
        _multiOtherControllers[field.key] = TextEditingController(
          text: extras.join(', '),
        );
      }
    } else if (field.type == 'select') {
      final str = raw?.toString().trim() ?? '';
      if (str.isNotEmpty) _selectValues[field.key] = str;
    } else {
      final rawText = raw?.toString() ?? '';
      final normalizedKey = field.key.toLowerCase();
      final isPhoneField =
          field.type == 'phone' ||
          normalizedKey.contains('mobile') ||
          normalizedKey.contains('phone') ||
          normalizedKey.contains('whatsapp') ||
          normalizedKey.contains('contact');
      _fieldControllers.putIfAbsent(
        field.key,
        () => TextEditingController(
          text: isPhoneField
              ? UserProfile.normalizeLocalPhone(rawText)
              : rawText,
        ),
      );
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _mobileController.dispose();
    _designationController.dispose();
    for (final c in _fieldControllers.values) {
      c.dispose();
    }
    for (final c in _multiOtherControllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<String?> _pickDataUrlImage({bool allowZoomAdjust = false}) async {
    try {
      Uint8List bytes;
      String fileName;
      if (widget.pickImage != null) {
        final res = await widget.pickImage!(ImageSource.gallery);
        if (res == null) return null;
        bytes = res.bytes;
        fileName = res.fileName;
      } else {
        final picked = await ImagePicker().pickImage(
          source: ImageSource.gallery,
          maxWidth: 1024,
          maxHeight: 1024,
          imageQuality: 85,
        );
        if (picked == null) return null;
        bytes = await picked.readAsBytes();
        fileName = picked.name;
      }
      if (allowZoomAdjust && mounted) {
        final adjusted = await showPhotoZoomCropDialog(
          context: context,
          imageBytes: bytes,
          fileName: fileName,
        );
        if (adjusted == null) return null;
        bytes = adjusted.bytes;
        fileName = adjusted.fileName;
      }
      final lower = fileName.toLowerCase();
      final mime = lower.endsWith('.png')
          ? 'image/png'
          : (lower.endsWith('.webp') ? 'image/webp' : 'image/jpeg');
      return 'data:$mime;base64,${base64Encode(bytes)}';
    } catch (e) {
      if (mounted) {
        setState(() => _submitError = 'Could not pick image: $e');
      }
      return null;
    }
  }

  Future<void> _save() async {
    if (_isSaving) return;
    if (!(_formKey.currentState?.validate() ?? false)) return;

    setState(() {
      _isSaving = true;
      _submitError = null;
    });

    try {
      final mergedCustom = Map<String, dynamic>.from(
        widget.user.customDetails ?? const <String, dynamic>{},
      );
      final schema = widget.userForm;

      if (schema != null && schema.enabled) {
        final activeFields = schema.collectFieldsForCategories(
          _selectedCategories,
        );
        for (final field in activeFields) {
          if (field.type == 'image') {
            final imgVal = _imageValues[field.key]?.trim() ?? '';
            if (field.required && imgVal.isEmpty) {
              throw AuthException('Please select an image for ${field.label}.');
            }
            if (imgVal.isNotEmpty) {
              mergedCustom[field.key] = imgVal;
            } else {
              mergedCustom.remove(field.key);
            }
          } else if (field.type == 'multi_select') {
            final selected = List<String>.from(
              _multiSelectValues[field.key] ?? const <String>[],
            );
            final otherText =
                _multiOtherControllers[field.key]?.text.trim() ?? '';
            if (otherText.isNotEmpty) {
              selected.add(otherText);
            }
            if (field.required && selected.isEmpty) {
              throw AuthException('Please select at least one ${field.label}.');
            }
            mergedCustom[field.key] = selected;
          } else if (field.type == 'select') {
            final sel = _selectValues[field.key]?.trim() ?? '';
            if (field.required && sel.isEmpty) {
              throw AuthException('Please select ${field.label}.');
            }
            mergedCustom[field.key] = sel;
          } else {
            final text = _fieldControllers[field.key]?.text.trim() ?? '';
            mergedCustom[field.key] = text;
          }
        }
      }

      final activeFields =
          schema?.collectFieldsForCategories(_selectedCategories) ??
          const <UserFormFieldDef>[];
      UserFormFieldDef? matchingField(List<String> aliases) {
        for (final field in activeFields) {
          final normalizedKey = field.key.toLowerCase().replaceAll(
            RegExp(r'[^a-z0-9]'),
            '',
          );
          final normalizedLabel = field.label.toLowerCase().replaceAll(
            RegExp(r'[^a-z0-9]'),
            '',
          );
          if (aliases.contains(normalizedKey) ||
              aliases.contains(normalizedLabel)) {
            return field;
          }
        }
        return null;
      }

      final mobileField = matchingField(const [
        'mobile',
        'mobilenumber',
        'phone',
        'phonenumber',
        'contactnumber',
      ]);
      final designationField = matchingField(const [
        'designation',
        'occupation',
        'post',
        'role',
      ]);
      final mobileValue = mobileField == null
          ? _mobileController.text.trim()
          : (mergedCustom[mobileField.key]?.toString().trim() ?? '');
      final designationValue = designationField == null
          ? _designationController.text.trim()
          : (mergedCustom[designationField.key]?.toString().trim() ?? '');
      if (mobileValue.isNotEmpty) mergedCustom['mobile'] = mobileValue;
      if (designationValue.isNotEmpty) {
        mergedCustom['designation'] = designationValue;
      }
      if (_editedLogo?.trim().isNotEmpty == true) {
        mergedCustom['logo'] = _editedLogo!.trim();
        mergedCustom['party_logo'] = _editedLogo!.trim();
      }

      final updated = await widget.authService.updateUserProfile(
        userId: widget.user.userId,
        fullName: _nameController.text.trim(),
        mobileNumber: mobileValue,
        profilePhotoUrl: _editedProfilePhoto != widget.user.profilePhotoUrl
            ? _editedProfilePhoto
            : null,
        userCategory: _selectedCategories.isNotEmpty
            ? _selectedCategories.first
            : '',
        userCategories: _selectedCategories,
        customDetails: mergedCustom,
        throwOnRemoteError: true,
      );

      PosterFrames.loadPersonalFramesFromUser(updated);

      if (mounted) {
        Navigator.of(context).pop(updated);
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isSaving = false;
          _submitError = e.toString();
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final schema = widget.userForm;
    final activeFields = (schema != null && schema.enabled)
        ? schema.collectFieldsForCategories(_selectedCategories)
        : const <UserFormFieldDef>[];
    final catField = schema?.categoryField;
    bool hasField(List<String> aliases) => activeFields.any((field) {
      final key = field.key.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
      final label = field.label.toLowerCase().replaceAll(
        RegExp(r'[^a-z0-9]'),
        '',
      );
      return aliases.contains(key) || aliases.contains(label);
    });
    final hasMobileField = hasField(const [
      'mobile',
      'mobilenumber',
      'phone',
      'phonenumber',
      'contactnumber',
    ]);
    final hasDesignationField = hasField(const [
      'designation',
      'occupation',
      'post',
      'role',
    ]);
    final hasLogoField = activeFields.any((field) {
      final key = field.key.toLowerCase();
      final label = field.label.toLowerCase();
      return field.type == 'image' &&
          (key.contains('logo') ||
              key.contains('symbol') ||
              label.contains('logo'));
    });

    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.88,
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20.0, 16.0, 20.0, 24.0),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'Edit Profile Details',
                        style: TextStyle(
                          fontSize: 17.0,
                          fontWeight: FontWeight.w800,
                          color: _kTextPrimary,
                        ),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close_rounded),
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ],
                ),
                const SizedBox(height: 12.0),

                // Profile Photo row
                Center(
                  child: Column(
                    children: [
                      ClipOval(
                        child: SizedBox(
                          width: 76.0,
                          height: 76.0,
                          child: (_editedProfilePhoto?.isNotEmpty ?? false)
                              ? DynamicMediaImage(
                                  source: _editedProfilePhoto!,
                                  width: 76.0,
                                  height: 76.0,
                                  borderRadius: 38.0,
                                )
                              : _InitialsAvatar(name: _nameController.text),
                        ),
                      ),
                      TextButton.icon(
                        key: const ValueKey('edit_sheet_change_photo_btn'),
                        icon: const Icon(
                          Icons.photo_camera_outlined,
                          size: 16.0,
                        ),
                        label: const Text('Change Profile Photo'),
                        onPressed: () async {
                          final dataUrl = await _pickDataUrlImage(
                            allowZoomAdjust: true,
                          );
                          if (dataUrl != null && mounted) {
                            setState(() => _editedProfilePhoto = dataUrl);
                          }
                        },
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12.0),

                // Core Name field
                TextFormField(
                  key: const ValueKey('edit_sheet_name_input'),
                  controller: _nameController,
                  decoration: const InputDecoration(
                    labelText: 'Full Name *',
                    border: OutlineInputBorder(),
                  ),
                  validator: (val) => (val == null || val.trim().isEmpty)
                      ? 'Name is required'
                      : null,
                ),
                const SizedBox(height: 14.0),
                if (!hasMobileField) ...[
                  TextFormField(
                    key: const ValueKey('edit_sheet_mobile_input'),
                    controller: _mobileController,
                    keyboardType: TextInputType.phone,
                    decoration: const InputDecoration(
                      labelText: 'Mobile Number',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 14.0),
                ],
                if (!hasDesignationField) ...[
                  TextFormField(
                    key: const ValueKey('edit_sheet_designation_input'),
                    controller: _designationController,
                    decoration: const InputDecoration(
                      labelText: 'Designation (હોદ્દો)',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 14.0),
                ],
                if (!hasLogoField) ...[
                  Row(
                    children: [
                      if (_editedLogo?.isNotEmpty == true)
                        DynamicMediaImage(
                          key: const ValueKey('edit_sheet_logo_preview'),
                          source: _editedLogo!,
                          width: 52,
                          height: 52,
                          fit: BoxFit.contain,
                        )
                      else
                        Container(
                          key: const ValueKey('edit_sheet_logo_placeholder'),
                          width: 52,
                          height: 52,
                          decoration: BoxDecoration(
                            color: _kPrimaryLight,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: const Icon(
                            Icons.image_outlined,
                            color: _kPrimary,
                          ),
                        ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          _editedLogo?.isNotEmpty == true
                              ? 'Logo selected'
                              : 'Logo (optional)',
                          style: const TextStyle(
                            color: _kTextPrimary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      TextButton.icon(
                        key: const ValueKey('edit_sheet_change_logo_btn'),
                        onPressed: () async {
                          final image = await _pickDataUrlImage();
                          if (image != null && mounted) {
                            setState(() => _editedLogo = image);
                          }
                        },
                        icon: const Icon(Icons.upload_rounded, size: 17),
                        label: const Text('Choose'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14.0),
                ],

                // Category / Categories selector
                if (schema != null &&
                    schema.enabled &&
                    catField != null &&
                    catField.options.isNotEmpty) ...[
                  Text(
                    catField.label,
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: _kTextPrimary,
                    ),
                  ),
                  const SizedBox(height: 6.0),
                  if (catField.allowMultiple)
                    Wrap(
                      spacing: 8.0,
                      runSpacing: 6.0,
                      children: catField.options.map((opt) {
                        final isSelected = _selectedCategories.contains(
                          opt.key,
                        );
                        return FilterChip(
                          label: Text(opt.label),
                          selected: isSelected,
                          onSelected: (checked) {
                            setState(() {
                              if (checked) {
                                _selectedCategories.add(opt.key);
                              } else {
                                _selectedCategories.remove(opt.key);
                              }
                            });
                          },
                        );
                      }).toList(),
                    )
                  else
                    DropdownButtonFormField<String>(
                      key: const ValueKey('edit_sheet_category_dropdown'),
                      initialValue:
                          _selectedCategories.isNotEmpty &&
                              catField.options.any(
                                (o) => o.key == _selectedCategories.first,
                              )
                          ? _selectedCategories.first
                          : null,
                      decoration: InputDecoration(
                        border: const OutlineInputBorder(),
                        hintText: 'Select ${catField.label}',
                      ),
                      items: catField.options
                          .map(
                            (o) => DropdownMenuItem<String>(
                              value: o.key,
                              child: Text(o.label),
                            ),
                          )
                          .toList(),
                      onChanged: (val) {
                        setState(() {
                          _selectedCategories = val == null || val.isEmpty
                              ? []
                              : [val];
                        });
                      },
                    ),
                  const SizedBox(height: 14.0),
                ],

                // Dynamic Fields
                for (final field in activeFields) ...[
                  _buildEditorField(field),
                  const SizedBox(height: 14.0),
                ],

                if (_submitError != null) ...[
                  Text(
                    _submitError!,
                    style: const TextStyle(
                      color: _kRed,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 10.0),
                ],

                ElevatedButton(
                  key: const ValueKey('edit_sheet_save_btn'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _kPrimary,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 14.0),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12.0),
                    ),
                  ),
                  onPressed: _isSaving ? null : _save,
                  child: _isSaving
                      ? const SizedBox(
                          width: 20.0,
                          height: 20.0,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.0,
                            color: Colors.white,
                          ),
                        )
                      : const Text(
                          'Save Changes',
                          style: TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildEditorField(UserFormFieldDef field) {
    final labelText = field.required ? '${field.label} *' : field.label;

    if (field.type == 'image') {
      final currentImg = _imageValues[field.key] ?? '';
      return Container(
        padding: const EdgeInsets.all(12.0),
        decoration: BoxDecoration(
          border: Border.all(color: _kBorder),
          borderRadius: BorderRadius.circular(10.0),
        ),
        child: Row(
          children: [
            if (currentImg.isNotEmpty)
              DynamicMediaImage(
                source: currentImg,
                width: 56.0,
                height: 56.0,
                borderRadius: 8.0,
              )
            else
              Container(
                width: 56.0,
                height: 56.0,
                decoration: BoxDecoration(
                  color: _kPrimaryLight,
                  borderRadius: BorderRadius.circular(8.0),
                ),
                child: const Icon(Icons.image_outlined, color: _kPrimary),
              ),
            const SizedBox(width: 12.0),
            Expanded(
              child: Text(
                labelText,
                style: const TextStyle(
                  fontSize: 13.0,
                  fontWeight: FontWeight.w600,
                  color: _kTextPrimary,
                ),
              ),
            ),
            TextButton(
              key: ValueKey('edit_field_img_${field.key}'),
              onPressed: () async {
                final dataUrl = await _pickDataUrlImage();
                if (dataUrl != null && mounted) {
                  setState(() => _imageValues[field.key] = dataUrl);
                }
              },
              child: Text(currentImg.isEmpty ? 'Upload' : 'Change'),
            ),
          ],
        ),
      );
    }

    if (field.type == 'select') {
      final current = _selectValues[field.key];
      final validInitial = (current != null && field.options.contains(current))
          ? current
          : null;
      return DropdownButtonFormField<String>(
        key: ValueKey('edit_field_select_${field.key}'),
        initialValue: validInitial,
        decoration: InputDecoration(
          labelText: labelText,
          border: const OutlineInputBorder(),
        ),
        items: field.options
            .map(
              (opt) => DropdownMenuItem<String>(value: opt, child: Text(opt)),
            )
            .toList(),
        onChanged: (val) => setState(() {
          if (val == null) {
            _selectValues.remove(field.key);
          } else {
            _selectValues[field.key] = val;
          }
        }),
        validator: (val) => field.required && (val == null || val.isEmpty)
            ? 'Please select ${field.label}'
            : null,
      );
    }

    if (field.type == 'multi_select') {
      final selected = _multiSelectValues.putIfAbsent(field.key, () => []);
      final otherController = _multiOtherControllers.putIfAbsent(
        field.key,
        () => TextEditingController(),
      );
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            labelText,
            style: const TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: _kTextPrimary,
            ),
          ),
          const SizedBox(height: 6.0),
          Wrap(
            spacing: 8.0,
            runSpacing: 6.0,
            children: field.options.map((opt) {
              final isSelected = selected.contains(opt);
              return FilterChip(
                label: Text(opt),
                selected: isSelected,
                onSelected: (checked) {
                  setState(() {
                    if (checked) {
                      selected.add(opt);
                    } else {
                      selected.remove(opt);
                    }
                  });
                },
              );
            }).toList(),
          ),
          if (field.allowOther) ...[
            const SizedBox(height: 8.0),
            TextFormField(
              controller: otherController,
              decoration: const InputDecoration(
                labelText: 'Other (optional)',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ],
      );
    }

    final controller = _fieldControllers.putIfAbsent(
      field.key,
      () => TextEditingController(),
    );
    final keyboardType = switch (field.type) {
      'textarea' => TextInputType.multiline,
      'number' => TextInputType.number,
      'email' => TextInputType.emailAddress,
      'phone' => TextInputType.phone,
      'link' => TextInputType.url,
      _ => TextInputType.text,
    };

    return TextFormField(
      key: ValueKey('edit_field_input_${field.key}'),
      controller: controller,
      keyboardType: keyboardType,
      maxLines: field.type == 'textarea' ? 3 : 1,
      decoration: InputDecoration(
        labelText: labelText,
        hintText: field.placeholder,
        border: const OutlineInputBorder(),
      ),
      validator: (val) => field.required && (val == null || val.trim().isEmpty)
          ? '${field.label} is required'
          : null,
    );
  }
}

/// Shows a confirmation snackbar when the user profile is updated.
void showProfileUpdatedSnackBar(BuildContext context) {
  ScaffoldMessenger.of(context).showSnackBar(
    const SnackBar(
      content: Text('Profile details updated!'),
      backgroundColor: _kGreen,
    ),
  );
}

/// Interactive photo crop / zoom / pan / rotate dialog displayed whenever the
/// user changes their profile photo from Settings (or Edit Profile sheet).
Future<({Uint8List bytes, String fileName})?> showPhotoZoomCropDialog({
  required BuildContext context,
  required Uint8List imageBytes,
  required String fileName,
}) {
  return showDialog<({Uint8List bytes, String fileName})>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) =>
        _PhotoZoomCropDialog(imageBytes: imageBytes, fileName: fileName),
  );
}

/// Renders the zoomed, panned, and rotated square crop from [imageBytes]
/// matching a [viewportSize] `InteractiveViewer` box with `BoxFit.cover`.
Uint8List renderAdjustedPhotoPng({
  required Uint8List imageBytes,
  required double scale,
  required double translationX,
  required double translationY,
  required int quarterTurns,
  double viewportSize = 260.0,
  int outputSize = 512,
}) {
  final decoded = img.decodeImage(imageBytes);
  if (decoded == null) return imageBytes;

  final turns = ((quarterTurns % 4) + 4) % 4;
  final img.Image src;
  switch (turns) {
    case 1:
      src = img.copyRotate(decoded, angle: 90);
      break;
    case 2:
      src = img.copyRotate(decoded, angle: 180);
      break;
    case 3:
      src = img.copyRotate(decoded, angle: 270);
      break;
    default:
      src = decoded;
      break;
  }

  final effectiveScale = scale.clamp(1.0, 4.0);
  final coverScale = math.max(
    viewportSize / src.width,
    viewportSize / src.height,
  );
  final dispW = src.width * coverScale;
  final dispH = src.height * coverScale;
  final offsetX = (viewportSize - dispW) / 2.0;
  final offsetY = (viewportSize - dispH) / 2.0;

  final output = img.Image(
    width: outputSize,
    height: outputSize,
    numChannels: 4,
  );

  for (var oy = 0; oy < outputSize; oy++) {
    final vy = (oy + 0.5) * viewportSize / outputSize;
    final cy = (vy - translationY) / effectiveScale;
    final sy = ((cy - offsetY) / coverScale).floor();

    for (var ox = 0; ox < outputSize; ox++) {
      final vx = (ox + 0.5) * viewportSize / outputSize;
      final cx = (vx - translationX) / effectiveScale;
      final sx = ((cx - offsetX) / coverScale).floor();

      if (sx >= 0 && sx < src.width && sy >= 0 && sy < src.height) {
        final px = src.getPixel(sx, sy);
        output.setPixelRgba(
          ox,
          oy,
          px.r.toInt(),
          px.g.toInt(),
          px.b.toInt(),
          px.a.toInt(),
        );
      } else {
        output.setPixelRgba(ox, oy, 0, 0, 0, 0);
      }
    }
  }

  return Uint8List.fromList(img.encodePng(output));
}

class _PhotoZoomCropDialog extends StatefulWidget {
  const _PhotoZoomCropDialog({
    required this.imageBytes,
    required this.fileName,
  });

  final Uint8List imageBytes;
  final String fileName;

  @override
  State<_PhotoZoomCropDialog> createState() => _PhotoZoomCropDialogState();
}

class _PhotoZoomCropDialogState extends State<_PhotoZoomCropDialog> {
  static const double _kViewportSize = 260.0;
  static const double _kMinScale = 1.0;
  static const double _kMaxScale = 4.0;

  final TransformationController _transformController =
      TransformationController();
  double _currentScale = 1.0;
  int _quarterTurns = 0;
  bool _isProcessing = false;

  @override
  void initState() {
    super.initState();
    _transformController.addListener(_onMatrixChanged);
  }

  @override
  void dispose() {
    _transformController.removeListener(_onMatrixChanged);
    _transformController.dispose();
    super.dispose();
  }

  void _onMatrixChanged() {
    final s = _transformController.value.getMaxScaleOnAxis().clamp(
      _kMinScale,
      _kMaxScale,
    );
    if ((s - _currentScale).abs() > 0.005 && mounted) {
      setState(() => _currentScale = s);
    }
  }

  void _setScale(double targetScale, double viewportSize) {
    final clamped = targetScale.clamp(_kMinScale, _kMaxScale);
    final m = _transformController.value;
    final oldScale = m.getMaxScaleOnAxis().clamp(_kMinScale, _kMaxScale);
    final oldTx = m.storage[12];
    final oldTy = m.storage[13];

    final center = viewportSize / 2.0;
    final cx = (center - oldTx) / oldScale;
    final cy = (center - oldTy) / oldScale;

    final minTranslation = viewportSize * (1.0 - clamped);
    final newTx = (center - cx * clamped).clamp(minTranslation, 0.0);
    final newTy = (center - cy * clamped).clamp(minTranslation, 0.0);

    _transformController.value = Matrix4.diagonal3Values(clamped, clamped, 1.0)
      ..setTranslationRaw(newTx, newTy, 0.0);
    setState(() => _currentScale = clamped);
  }

  void _resetTransform() {
    _transformController.value = Matrix4.identity();
    setState(() {
      _currentScale = 1.0;
      _quarterTurns = 0;
    });
  }

  void _confirmSave(double viewportSize) {
    if (_isProcessing) return;
    setState(() => _isProcessing = true);
    final m = _transformController.value;
    final adjustedBytes = renderAdjustedPhotoPng(
      imageBytes: widget.imageBytes,
      scale: m.getMaxScaleOnAxis(),
      translationX: m.storage[12],
      translationY: m.storage[13],
      quarterTurns: _quarterTurns,
      viewportSize: viewportSize,
    );
    final baseName = widget.fileName.replaceAll(RegExp(r'\.[^.]+$'), '');
    final outName = '${baseName.isEmpty ? 'profile' : baseName}.png';
    Navigator.of(context).pop((bytes: adjustedBytes, fileName: outName));
  }

  @override
  Widget build(BuildContext context) {
    final screenW = MediaQuery.of(context).size.width;
    final viewportSize = math.min(
      _kViewportSize,
      math.max(180.0, screenW - 96.0),
    );
    return AlertDialog(
      key: const ValueKey('photo_adjust_dialog'),
      insetPadding: const EdgeInsets.symmetric(
        horizontal: 16.0,
        vertical: 24.0,
      ),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20.0)),
      title: const Row(
        children: [
          Icon(Icons.crop_rounded, color: _kPrimary, size: 22.0),
          SizedBox(width: 8.0),
          Expanded(
            child: Text(
              'Adjust Profile Photo',
              style: TextStyle(
                fontSize: 16.5,
                fontWeight: FontWeight.w800,
                color: _kTextPrimary,
              ),
            ),
          ),
        ],
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'Pinch, drag, rotate, or use the slider to zoom in or out',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12.0, color: _kTextSecondary),
            ),
            const SizedBox(height: 12.0),
            ClipRRect(
              borderRadius: BorderRadius.circular(16.0),
              child: Container(
                width: viewportSize,
                height: viewportSize,
                color: const Color(0xFF0F172A),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    InteractiveViewer(
                      key: const ValueKey('photo_adjust_interactive_viewer'),
                      transformationController: _transformController,
                      minScale: _kMinScale,
                      maxScale: _kMaxScale,
                      panEnabled: true,
                      scaleEnabled: true,
                      child: SizedBox(
                        width: viewportSize,
                        height: viewportSize,
                        child: RotatedBox(
                          quarterTurns: _quarterTurns,
                          child: Image.memory(
                            widget.imageBytes,
                            fit: BoxFit.cover,
                          ),
                        ),
                      ),
                    ),
                    // Circular frame alignment ring overlay (non-blocking)
                    IgnorePointer(
                      child: Container(
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.75),
                            width: 2.0,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12.0),
            Row(
              children: [
                IconButton(
                  key: const ValueKey('photo_adjust_zoom_out_btn'),
                  tooltip: 'Zoom out',
                  icon: const Icon(Icons.zoom_out_rounded, color: _kPrimary),
                  onPressed: _currentScale > _kMinScale
                      ? () => _setScale(_currentScale - 0.25, viewportSize)
                      : null,
                ),
                Expanded(
                  child: Slider(
                    key: const ValueKey('photo_adjust_zoom_slider'),
                    min: _kMinScale,
                    max: _kMaxScale,
                    activeColor: _kPrimary,
                    value: _currentScale,
                    onChanged: (v) => _setScale(v, viewportSize),
                  ),
                ),
                IconButton(
                  key: const ValueKey('photo_adjust_zoom_in_btn'),
                  tooltip: 'Zoom in',
                  icon: const Icon(Icons.zoom_in_rounded, color: _kPrimary),
                  onPressed: _currentScale < _kMaxScale
                      ? () => _setScale(_currentScale + 0.25, viewportSize)
                      : null,
                ),
                Text(
                  '${_currentScale.toStringAsFixed(1)}x',
                  key: const ValueKey('photo_adjust_zoom_label'),
                  style: const TextStyle(
                    fontSize: 12.0,
                    fontWeight: FontWeight.w700,
                    color: _kTextPrimary,
                  ),
                ),
              ],
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                TextButton.icon(
                  key: const ValueKey('photo_adjust_rotate_btn'),
                  icon: const Icon(Icons.rotate_right_rounded, size: 18.0),
                  label: const Text('Rotate'),
                  onPressed: () {
                    setState(() => _quarterTurns = (_quarterTurns + 1) % 4);
                  },
                ),
                const SizedBox(width: 8.0),
                TextButton.icon(
                  key: const ValueKey('photo_adjust_reset_btn'),
                  icon: const Icon(Icons.refresh_rounded, size: 18.0),
                  label: const Text('Reset'),
                  onPressed: _resetTransform,
                ),
              ],
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          key: const ValueKey('photo_adjust_cancel_btn'),
          onPressed: _isProcessing ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancel', style: TextStyle(color: _kTextSecondary)),
        ),
        ElevatedButton(
          key: const ValueKey('photo_adjust_save_btn'),
          style: ElevatedButton.styleFrom(
            backgroundColor: _kPrimary,
            foregroundColor: Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10.0),
            ),
          ),
          onPressed: _isProcessing ? null : () => _confirmSave(viewportSize),
          child: const Text('Save Photo'),
        ),
      ],
    );
  }
}
