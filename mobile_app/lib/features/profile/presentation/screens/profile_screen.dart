import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';
import 'package:panchayat_post/core/models/app_remote_config.dart';
import 'package:panchayat_post/core/services/app_config_service.dart';
import 'package:panchayat_post/core/services/background_remover_service.dart';
import 'package:panchayat_post/core/widgets/panchayat_bottom_nav.dart';
import 'package:panchayat_post/core/widgets/responsive_layout.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:panchayat_post/core/constants/app_assets.dart';
import 'package:panchayat_post/core/localization/app_localizations.dart';
import 'package:panchayat_post/core/localization/locale_controller.dart';
import 'package:panchayat_post/core/routes/app_routes.dart';
import 'package:panchayat_post/features/auth/data/auth_service.dart';
import 'package:panchayat_post/features/auth/domain/models/user_form_schema.dart';
import 'package:panchayat_post/features/auth/domain/models/user_profile.dart';
import 'package:panchayat_post/features/editor/presentation/widgets/poster_frame_overlay.dart';
import 'package:panchayat_post/features/profile/presentation/widgets/dynamic_user_profile_section.dart';
import 'package:panchayat_post/features/subscription/data/subscription_service.dart';
import 'package:panchayat_post/features/subscription/domain/models/account_status.dart';
import 'package:panchayat_post/features/subscription/presentation/widgets/subscription_badges.dart';

// ─── Design tokens ───────────────────────────────────────────────────────────
const _kBg = Color(0xFFFAF9FC);
const _kSurface = Color(0xFFFFFFFF);
const _kPrimary = Color(0xFF7654C8);
const _kPrimaryLight = Color(0xFFEEE8FA);
const _kTextPrimary = Color(0xFF252238);
const _kTextSecondary = Color(0xFF858194);
const _kBorder = Color(0xFFECEAF0);
const _kGreen = Color(0xFF16A34A);
const _kGreenLight = Color(0xFFD1FAE5);
const _kRed = Color(0xFFEF4444);
// ─────────────────────────────────────────────────────────────────────────────

/// Screen 15: User Profile & Account Management
/// Pixel-perfect recreation of approved reference image media_1795420340043_63766ac5.jpg
class ProfileScreen extends StatefulWidget {
  const ProfileScreen({
    super.key,
    this.authService,
    this.pickProfileImage,
    this.removeProfileBackground,
  });

  final AuthService? authService;
  final Future<({Uint8List bytes, String fileName})?> Function(
    ImageSource source,
  )?
  pickProfileImage;
  final Future<({Uint8List bytes, bool removedBackground})> Function({
    required Uint8List originalBytes,
    String? filePath,
  })?
  removeProfileBackground;

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen>
    with WidgetsBindingObserver {
  late AuthService _authService;

  UserProfile? _currentUser;
  UserFormSchema? _userForm;
  bool _isLoading = true;
  bool _isUploadingPhoto = false;
  bool _notificationsEnabled = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _authService = widget.authService ?? AuthService();
    _loadProfile();
    _loadNotificationPref();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      SubscriptionService.instance.fetchLimits();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _loadProfile() async {
    setState(() => _isLoading = true);
    UserFormSchema? fetchedForm = _userForm;
    final results = await Future.wait([
      _authService.getCurrentUser(refreshRemote: true),
      _authService.fetchUserFormSchema().then<UserFormSchema?>(
        (schema) => schema,
        onError: (_) => fetchedForm,
      ),
      SubscriptionService.instance.fetchLimits(),
      AppConfigService.instance.fetchSupportSettings(),
    ]);
    final user = results[0] as UserProfile?;
    fetchedForm = results[1] as UserFormSchema?;
    PosterFrames.loadPersonalFramesFromUser(user);
    if (mounted) {
      setState(() {
        _currentUser = user;
        _userForm = fetchedForm;
        _isLoading = false;
      });
    }
  }

  Future<void> _openEditDynamicProfile() async {
    final user = _currentUser;
    if (user == null) return;
    final updated = await showEditDynamicProfileSheet(
      context: context,
      user: user,
      userForm: _userForm,
      authService: _authService,
      pickImage: widget.pickProfileImage,
    );
    if (updated != null && mounted) {
      setState(() => _currentUser = updated);
      showProfileUpdatedSnackBar(context);
      await _loadProfile();
    }
  }

  Future<void> _loadNotificationPref() async {
    final prefs = await SharedPreferences.getInstance();
    if (mounted) {
      setState(() {
        _notificationsEnabled = prefs.getBool('notifications_enabled') ?? true;
      });
    }
  }

  Future<void> _toggleNotifications(bool value) async {
    setState(() => _notificationsEnabled = value);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('notifications_enabled', value);
  }

  Future<void> _changeProfilePhotoFromOverview() async {
    if (_isUploadingPhoto || _currentUser == null) return;
    final updated = await _pickCropAndSaveProfilePhoto(
      context: context,
      user: _currentUser!,
      authService: _authService,
      pickProfileImage: widget.pickProfileImage,
      removeProfileBackground: widget.removeProfileBackground,
      onUploadingChanged: (loading) {
        if (mounted) setState(() => _isUploadingPhoto = loading);
      },
    );
    if (updated != null && mounted) {
      PosterFrames.loadPersonalFramesFromUser(updated);
      setState(() => _currentUser = updated);
      await _loadProfile();
    }
  }

  Future<void> _confirmLogout(AppStrings s) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20.0),
        ),
        title: Text(
          s.logoutConfirmTitle,
          key: const ValueKey('logout_dialog_title'),
          style: const TextStyle(
            fontSize: 17.0,
            fontWeight: FontWeight.w800,
            color: _kTextPrimary,
          ),
        ),
        content: Text(
          s.logoutConfirmMessage,
          style: const TextStyle(
            fontSize: 13.5,
            color: _kTextSecondary,
            height: 1.4,
          ),
        ),
        actions: [
          TextButton(
            key: const ValueKey('logout_cancel_btn'),
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(
              s.cancelAction,
              style: const TextStyle(color: _kTextSecondary),
            ),
          ),
          ElevatedButton(
            key: const ValueKey('logout_confirm_btn'),
            style: ElevatedButton.styleFrom(
              backgroundColor: _kRed,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10.0),
              ),
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(s.logoutAction),
          ),
        ],
      ),
    );

    if (confirmed == true && mounted) {
      try {
        await _authService.logout();
        if (mounted) {
          Navigator.of(context)
              .pushNamedAndRemoveUntil(AppRoutes.welcome, (route) => false);
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Logout failed. Please try again.'),
              backgroundColor: _kRed,
            ),
          );
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final locale = LocaleScope.of(context);
    final s = locale.strings;
    final isDesktop = isDesktopViewport(context);

    return Scaffold(
      backgroundColor: _kBg,
      body: DesktopNavigationShell(
        selectedIndex: -1,
        activeRouteName: AppRoutes.profile,
        uniqueId: _currentUser?.uniqueId,
        maxContentWidth: 1180.0,
        topBar: isDesktop
            ? DesktopTopHeaderBar(
                title: s.profileTitle,
                subtitle: s.profileSubtitle,
                uniqueId: _currentUser?.uniqueId,
              )
            : null,
        body: SafeArea(
          child: Column(
            children: [
              if (!isDesktop) _buildHeader(s),
              Expanded(
                child: _isLoading
                    ? const Center(
                        child: CircularProgressIndicator(color: _kPrimary),
                      )
                    : SingleChildScrollView(
                        physics: const BouncingScrollPhysics(),
                        padding: isDesktop
                            ? const EdgeInsets.symmetric(
                                horizontal: 20.0,
                                vertical: 20.0,
                              )
                            : EdgeInsets.zero,
                        child: isDesktop
                            ? Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(
                                    flex: 5,
                                    child: Column(
                                      children: [
                                        _buildProfileOverviewCard(s, locale),
                                        const SizedBox(height: 16.0),
                                        _buildPersonalInfoSection(s),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 16.0),
                                  Expanded(
                                    flex: 6,
                                    child: Column(
                                      children: [
                                        _buildPreferencesSection(s, locale),
                                        const SizedBox(height: 16.0),
                                        _buildAccountSupportSection(s),
                                        const SizedBox(height: 16.0),
                                        _buildLogoutButton(s),
                                      ],
                                    ),
                                  ),
                                ],
                              )
                            : Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const SizedBox(height: 14.0),
                                  _buildProfileOverviewCard(s, locale),
                                  const SizedBox(height: 14.0),
                                  _buildPersonalInfoSection(s),
                                  const SizedBox(height: 14.0),
                                  _buildPreferencesSection(s, locale),
                                  const SizedBox(height: 14.0),
                                  _buildAccountSupportSection(s),
                                  const SizedBox(height: 14.0),
                                  _buildLogoutButton(s),
                                  const SizedBox(height: 20.0),
                                ],
                              ),
                      ),
              ),
              _buildBottomNavBar(s),
            ],
          ),
        ),
      ),
    );
  }

  // ── 1. Top Header ──────────────────────────────────────────────────────────
  Widget _buildHeader(AppStrings s) {
    return Container(
      key: const ValueKey('profile_header'),
      padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 10.0),
      color: _kSurface,
      child: Row(
        children: [
          // Logo box
          Container(
            width: 44.0,
            height: 44.0,
            padding: const EdgeInsets.all(5.0),
            decoration: BoxDecoration(
              color: _kSurface,
              borderRadius: BorderRadius.circular(12.0),
              border: Border.all(color: _kBorder),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.04),
                  blurRadius: 6,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            child: Image.asset(
              AppAssets.panchayatLogo,
              fit: BoxFit.contain,
              errorBuilder: (_, _, _) => const Icon(
                Icons.account_balance_rounded,
                color: Color(0xFFEA580C),
                size: 22.0,
              ),
            ),
          ),
          const SizedBox(width: 10.0),

          // Title + subtitle
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  s.profileTitle,
                  key: const ValueKey('profile_page_title'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 18.0,
                    fontWeight: FontWeight.w800,
                    color: _kTextPrimary,
                  ),
                ),
                Text(
                  s.profileSubtitle,
                  key: const ValueKey('profile_page_subtitle'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 11.5,
                    color: _kTextSecondary,
                  ),
                ),
              ],
            ),
          ),

          // Settings gear
          InkWell(
            key: const ValueKey('profile_settings_btn'),
            borderRadius: BorderRadius.circular(10.0),
            onTap: () => Navigator.of(context).pushNamed(AppRoutes.settings),
            child: Container(
              padding: const EdgeInsets.all(8.0),
              decoration: BoxDecoration(
                color: _kPrimaryLight,
                borderRadius: BorderRadius.circular(10.0),
              ),
              child: const Icon(
                Icons.settings_outlined,
                color: _kPrimary,
                size: 20.0,
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ── 2. Profile Overview Card ───────────────────────────────────────────────
  Widget _buildProfileOverviewCard(AppStrings s, LocaleController locale) {
    final name = _currentUser?.effectiveDisplayName ?? 'Guest User';
    final mobile = _currentUser?.effectiveMobile ?? '—';
    final emailFromProfile = _currentUser?.getFrameOrDetailString(const [
      'email',
      'emailAddress',
    ]);
    final email = (emailFromProfile != null && emailFromProfile.isNotEmpty)
        ? emailFromProfile
        : (_currentUser?.username.trim().isNotEmpty == true
              ? '${_currentUser!.username.trim()}@panchayatpost.in'
              : '—');

    return Container(
      key: const ValueKey('profile_overview_card'),
      margin: const EdgeInsets.symmetric(horizontal: 16.0),
      padding: const EdgeInsets.all(16.0),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFFF3EDFF), Color(0xFFEEE8FA)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(20.0),
        border: Border.all(color: _kBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Avatar + camera icon
              _EditableProfileAvatar(
                photoUrl: _currentUser?.profilePhotoUrl,
                displayName: name,
                radius: 36.0,
                isUploading: _isUploadingPhoto,
                buttonKey: const ValueKey('profile_change_photo_btn'),
                onTap: _isUploadingPhoto
                    ? null
                    : _changeProfilePhotoFromOverview,
              ),
              const SizedBox(width: 14.0),

              // Name + verified badge + contact
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      key: const ValueKey('profile_user_name'),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 16.5,
                        fontWeight: FontWeight.w800,
                        color: _kTextPrimary,
                      ),
                    ),
                    const SizedBox(height: 4.0),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8.0,
                        vertical: 2.0,
                      ),
                      decoration: BoxDecoration(
                        color: _kGreenLight,
                        borderRadius: BorderRadius.circular(20.0),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.check_circle_rounded,
                            color: _kGreen,
                            size: 12.0,
                          ),
                          const SizedBox(width: 4.0),
                          Flexible(
                            child: Text(
                              s.verifiedAccountBadge,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                                color: _kGreen,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (_currentUser?.uniqueId != null) ...[
                      const SizedBox(height: 6.0),
                      GestureDetector(
                        onTap: () {
                          Clipboard.setData(
                            ClipboardData(text: '#${_currentUser!.uniqueId}'),
                          );
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text('User ID copied!'),
                              duration: Duration(seconds: 1),
                              backgroundColor: Color(0xFF7654C8),
                            ),
                          );
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFEEE8FA),
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(
                              color: const Color(0xFF7654C8),
                              width: 1,
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.tag_rounded,
                                size: 11,
                                color: Color(0xFF7654C8),
                              ),
                              const SizedBox(width: 3),
                              Flexible(
                                child: Text(
                                  'ID: #${_currentUser!.uniqueId}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w700,
                                    color: Color(0xFF7654C8),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 5),
                              const Icon(
                                Icons.copy_rounded,
                                size: 10,
                                color: Color(0xFF7654C8),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 8.0),
                    Row(
                      children: [
                        const Icon(
                          Icons.phone_rounded,
                          size: 12.0,
                          color: _kTextSecondary,
                        ),
                        const SizedBox(width: 5.0),
                        Flexible(
                          child: Text(
                            mobile,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 11.5,
                              color: _kTextPrimary,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2.0),
                    Row(
                      children: [
                        const Icon(
                          Icons.email_outlined,
                          size: 12.0,
                          color: _kTextSecondary,
                        ),
                        const SizedBox(width: 5.0),
                        Flexible(
                          child: Text(
                            email,
                            style: const TextStyle(
                              fontSize: 11.5,
                              color: _kTextPrimary,
                              fontWeight: FontWeight.w500,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                    if (_currentUser?.postTitle?.trim().isNotEmpty == true) ...[
                      const SizedBox(height: 3.0),
                      Row(
                        children: [
                          const Icon(
                            Icons.badge_outlined,
                            size: 12.0,
                            color: _kTextSecondary,
                          ),
                          const SizedBox(width: 5.0),
                          Flexible(
                            child: Text(
                              _currentUser!.postTitle!,
                              key: const ValueKey('profile_designation'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 11.5,
                                color: _kTextPrimary,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                    if (_currentUser?.partyLogoUrl?.isNotEmpty == true) ...[
                      const SizedBox(height: 5.0),
                      DynamicMediaImage(
                        key: const ValueKey('profile_logo_preview'),
                        source: _currentUser!.partyLogoUrl!,
                        width: 42,
                        height: 42,
                        fit: BoxFit.contain,
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12.0),

          // Plan badge & remaining downloads
          ValueListenableBuilder<AccountStatus?>(
            valueListenable: SubscriptionService.instance.statusNotifier,
            builder: (context, status, _) {
              final premiumFlag = _currentUser?.getFrameOrDetailString(const [
                'isUnlimitedPremium',
              ])?.toLowerCase();
              final hasActivePlan =
                  status?.hasActivePlan == true ||
                  premiumFlag == 'true' ||
                  _currentUser?.frameData?['isUnlimitedPremium'] == true;
              return Row(
                children: [
                  const Expanded(
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: AccountPlanChip(),
                    ),
                  ),
                  if (!hasActivePlan) ...[
                    const SizedBox(width: 8.0),
                    GestureDetector(
                      key: const ValueKey('profile_upgrade_button'),
                      onTap: () =>
                          Navigator.of(context)
                              .pushNamed(AppRoutes.subscription),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: _kPrimary,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: const Text(
                          'Upgrade',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  // ── 3. Personal Information Section ───────────────────────────────────────
  Widget _buildPersonalInfoSection(AppStrings s) {
    return DynamicUserDetailsSection(
      sectionKey: const ValueKey('personal_info_section'),
      title: s.personalInfoTitle,
      user: _currentUser,
      userForm: _userForm,
      onEditPressed: _openEditDynamicProfile,
      editButtonKey: const ValueKey('profile_dynamic_edit_btn'),
      fallbackMobileLabel: s.mobileNumberLabel,
      fallbackEmailLabel: s.emailAddressLabel,
      fallbackVillageLabel: s.villageCityLabel,
      fallbackDistrictLabel: s.districtLabel,
      fallbackNameLabel: s.fullNameLabel,
    );
  }

  // ── 4. Preferences Section ─────────────────────────────────────────────────
  Widget _buildPreferencesSection(AppStrings s, LocaleController locale) {
    return _SectionCard(
      key: const ValueKey('preferences_section'),
      title: s.preferencesTitle,
      children: [
        // App Language
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 12.0),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(7.0),
                decoration: BoxDecoration(
                  color: _kPrimaryLight,
                  borderRadius: BorderRadius.circular(8.0),
                ),
                child: const Icon(
                  Icons.language_rounded,
                  color: _kPrimary,
                  size: 18.0,
                ),
              ),
              const SizedBox(width: 12.0),
              Expanded(
                child: Text(
                  s.appLanguageLabel,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: _kTextPrimary,
                  ),
                ),
              ),
              const SizedBox(width: 8.0),
              // Language chips
              Flexible(
                child: Wrap(
                  spacing: 6.0,
                  runSpacing: 6.0,
                  alignment: WrapAlignment.end,
                  children: [
                    _LangChip(
                      label: 'Gujarati',
                      code: 'gu',
                      isSelected: locale.currentLanguageCode == 'gu',
                      onTap: () => locale.setLanguage('gu'),
                    ),
                    _LangChip(
                      label: 'English',
                      code: 'en',
                      isSelected: locale.currentLanguageCode == 'en',
                      onTap: () => locale.setLanguage('en'),
                    ),
                    _LangChip(
                      label: 'Hindi',
                      code: 'hi',
                      isSelected: locale.currentLanguageCode == 'hi',
                      onTap: () => locale.setLanguage('hi'),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const Divider(height: 1, color: _kBorder),

        // Notification Preferences
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 12.0),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(7.0),
                decoration: BoxDecoration(
                  color: _kPrimaryLight,
                  borderRadius: BorderRadius.circular(8.0),
                ),
                child: const Icon(
                  Icons.notifications_outlined,
                  color: _kPrimary,
                  size: 18.0,
                ),
              ),
              const SizedBox(width: 12.0),
              Expanded(
                child: Text(
                  s.notificationPrefLabel,
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: _kTextPrimary,
                  ),
                ),
              ),
              Switch(
                key: const ValueKey('notifications_switch'),
                value: _notificationsEnabled,
                activeThumbColor: Colors.white,
                activeTrackColor: _kPrimary,
                onChanged: _toggleNotifications,
              ),
            ],
          ),
        ),
      ],
    );
  }

  // ── 5. Account & Support Section ───────────────────────────────────────────
  Widget _buildAccountSupportSection(AppStrings s) {
    return ValueListenableBuilder<AppRemoteConfig>(
      valueListenable: AppConfigService.instance.configNotifier,
      builder: (context, config, _) {
        final showWhatsapp =
            config.supportShowInHelpPage && config.whatsappDigits.isNotEmpty;

        return _SectionCard(
          key: const ValueKey('account_support_section'),
          title: s.accountSupportTitle,
          children: [
            _SupportRow(
              key: const ValueKey('account_security_row'),
              icon: Icons.shield_outlined,
              label: s.accountSecurityLabel,
              onTap: _showAccountSecuritySheet,
            ),
            if (showWhatsapp)
              _SupportRow(
                key: const ValueKey('whatsapp_support_row'),
                icon: Icons.chat_rounded,
                label:
                    'WhatsApp Support (${config.adminWhatsappNumber.isNotEmpty ? config.adminWhatsappNumber : '+${config.whatsappDigits}'})',
                onTap: () => openWhatsAppSupport(
                  uniqueId: _currentUser?.uniqueId,
                  context: context,
                ),
              ),
            _SupportRow(
              key: const ValueKey('help_support_row'),
              icon: Icons.headset_mic_outlined,
              label: s.helpSupportLabel,
              onTap: _showHelpSupportSheet,
            ),
            _SupportRow(
              key: const ValueKey('about_panchayat_row'),
              icon: Icons.info_outline_rounded,
              label: s.aboutPanchayatPostLabel,
              onTap: _showAboutSheet,
            ),
            _SupportRow(
              key: const ValueKey('privacy_policy_row'),
              icon: Icons.verified_user_outlined,
              label: s.privacyPolicyLabel,
              onTap: _showPrivacySheet,
            ),
            _SupportRow(
              key: const ValueKey('terms_conditions_row'),
              icon: Icons.description_outlined,
              label: s.termsConditionsLabel,
              onTap: _showTermsSheet,
              isLast: true,
            ),
          ],
        );
      },
    );
  }

  // ── 6. Logout Button ────────────────────────────────────────────────────────
  Widget _buildLogoutButton(AppStrings s) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16.0),
      child: GestureDetector(
        key: const ValueKey('logout_btn'),
        onTap: () => _confirmLogout(s),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 14.0),
          decoration: BoxDecoration(
            color: const Color(0xFFFFF1F1),
            borderRadius: BorderRadius.circular(16.0),
            border: Border.all(color: const Color(0xFFFFCDD2)),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.logout_rounded, color: _kRed, size: 20.0),
              const SizedBox(width: 10.0),
              Text(
                s.logoutAction,
                style: const TextStyle(
                  fontSize: 15.0,
                  fontWeight: FontWeight.w700,
                  color: _kRed,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ── 7. Bottom Navigation Bar ────────────────────────────────────────────────
  Widget _buildBottomNavBar(AppStrings s) {
    return PanchayatBottomNavBar(
      selectedIndex: 4,
      uniqueId: _currentUser?.uniqueId,
    );
  }

  // ── Support Sheet Helpers ──────────────────────────────────────────────────
  void _showAccountSecuritySheet() {
    _showInfoSheet(
      title: 'Account Security',
      icon: Icons.shield_outlined,
      content: 'Your account is protected with a secure password. To change your password, log out and use the "Forgot Password" option on the login screen.',
    );
  }

  void _showHelpSupportSheet() {
    showHelpSupportSheet(context, uniqueId: _currentUser?.uniqueId);
  }

  void _showAboutSheet() {
    _showInfoSheet(
      title: 'About Panchayat Post',
      icon: Icons.info_outline_rounded,
      content: 'Panchayat Post v1.0.0\n\nA platform for village communities to create and share beautiful festival and government posters.\n\nBuilt with ❤️ for Bharat.',
    );
  }

  void _showPrivacySheet() {
    _showInfoSheet(
      title: 'Privacy Policy',
      icon: Icons.verified_user_outlined,
      content: 'We respect your privacy. Personal information is stored locally on your device and is not shared with any third parties without your explicit consent.',
    );
  }

  void _showTermsSheet() {
    _showInfoSheet(
      title: 'Terms & Conditions',
      icon: Icons.description_outlined,
      content: 'By using Panchayat Post, you agree to use the app for lawful purposes only. All poster designs created remain the intellectual property of their creators.',
    );
  }

  void _showInfoSheet({
    required String title,
    required IconData icon,
    required String content,
  }) {
    showAdaptiveModalSheet<void>(
      context: context,
      isScrollControlled: false,
      desktopMaxWidth: 500.0,
      backgroundColor: _kSurface,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24.0),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10.0),
                    decoration: BoxDecoration(
                      color: _kPrimaryLight,
                      borderRadius: BorderRadius.circular(12.0),
                    ),
                    child: Icon(icon, color: _kPrimary, size: 22.0),
                  ),
                  const SizedBox(width: 12.0),
                  Expanded(
                    child: Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 17.0,
                        fontWeight: FontWeight.w800,
                        color: _kTextPrimary,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16.0),
              Flexible(
                child: SingleChildScrollView(
                  child: Text(
                    content,
                    style: const TextStyle(
                      fontSize: 13.5,
                      color: _kTextSecondary,
                      height: 1.5,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 16.0),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: _kPrimary,
                  foregroundColor: Colors.white,
                  minimumSize: const Size(double.infinity, 44.0),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12.0),
                  ),
                ),
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('Close'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ── Reusable Widgets & Photo Picker Helpers ───────────────────────────────

class _EditableProfileAvatar extends StatelessWidget {
  const _EditableProfileAvatar({
    required this.photoUrl,
    required this.displayName,
    required this.radius,
    required this.isUploading,
    required this.buttonKey,
    this.onTap,
  });

  final String? photoUrl;
  final String displayName;
  final double radius;
  final bool isUploading;
  final Key buttonKey;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final size = radius * 2.0;
    final badgeSize = radius >= 40 ? 28.0 : 24.0;
    return GestureDetector(
      key: buttonKey,
      onTap: onTap,
      child: Stack(
        children: [
          Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(
                color: radius >= 40 ? _kPrimaryLight : _kPrimary,
                width: radius >= 40 ? 3.0 : 2.5,
              ),
              color: (photoUrl != null && photoUrl!.isNotEmpty)
                  ? Colors.transparent
                  : _kPrimaryLight,
            ),
            child: ClipOval(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  _buildAvatarImage(photoUrl, displayName),
                  if (isUploading)
                    Container(
                      color: Colors.black.withValues(alpha: 0.45),
                      child: const Center(
                        child: SizedBox(
                          width: 22.0,
                          height: 22.0,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.5,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          Positioned(
            bottom: 0,
            right: 0,
            child: Container(
              width: badgeSize,
              height: badgeSize,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: _kPrimary,
                border: Border.all(color: Colors.white, width: 2.0),
              ),
              child: Icon(
                Icons.camera_alt_rounded,
                color: Colors.white,
                size: badgeSize * 0.52,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAvatarImage(String? rawUrl, String name) {
    final trimmed = rawUrl?.trim() ?? '';
    if (trimmed.isEmpty) {
      return _DefaultAvatar(name: name);
    }
    final resolved = trimmed.startsWith('data:')
        ? trimmed
        : AppConfigService.instance.resolveMediaUrl(trimmed);
    if (resolved.startsWith('http://') || resolved.startsWith('https://')) {
      return Image.network(
        resolved,
        key: ValueKey(resolved),
        fit: BoxFit.cover,
        gaplessPlayback: true,
        errorBuilder: (_, _, _) => _DefaultAvatar(name: name),
      );
    }
    if (trimmed.startsWith('data:') || trimmed.length > 200) {
      try {
        final b64 = trimmed.contains(',') ? trimmed.split(',').last : trimmed;
        final bytes = base64Decode(b64.replaceAll(RegExp(r'\s+'), ''));
        return Image.memory(
          bytes,
          key: ValueKey('profile_mem_${bytes.length}_${trimmed.hashCode}'),
          fit: BoxFit.cover,
          gaplessPlayback: true,
          errorBuilder: (_, _, _) => _DefaultAvatar(name: name),
        );
      } catch (_) {
        return _DefaultAvatar(name: name);
      }
    }
    return _DefaultAvatar(name: name);
  }
}

({Uint8List bytes, String fileName}) _cropProfilePhotoSquare(
  Uint8List originalBytes,
  String originalFileName, {
  bool forcePng = false,
}) {
  final decoded = img.decodeImage(originalBytes);
  if (decoded == null) {
    return (bytes: originalBytes, fileName: originalFileName);
  }
  final targetSide =
      (decoded.width < decoded.height ? decoded.width : decoded.height).clamp(
        1,
        800,
      );
  final cropped = img.copyResizeCropSquare(decoded, size: targetSide);
  final hasAlpha = forcePng || decoded.numChannels >= 4;
  if (hasAlpha) {
    return (
      bytes: Uint8List.fromList(img.encodePng(cropped)),
      fileName: BackgroundRemoverService.ensurePngFileName(originalFileName),
    );
  }
  return (
    bytes: Uint8List.fromList(img.encodeJpg(cropped, quality: 88)),
    fileName: 'profile_avatar.jpg',
  );
}

Future<UserProfile?> _pickCropAndSaveProfilePhoto({
  required BuildContext context,
  required UserProfile user,
  required AuthService authService,
  required ValueChanged<bool> onUploadingChanged,
  Future<({Uint8List bytes, String fileName})?> Function(ImageSource source)?
  pickProfileImage,
  Future<({Uint8List bytes, bool removedBackground})> Function({
    required Uint8List originalBytes,
    String? filePath,
  })?
  removeProfileBackground,
}) async {
  final source = await showAdaptiveModalSheet<ImageSource>(
    context: context,
    isScrollControlled: false,
    desktopMaxWidth: 440.0,
    backgroundColor: Colors.white,
    builder: (ctx) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12.0),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 20.0, vertical: 6.0),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  'Change Profile Photo',
                  style: TextStyle(
                    fontSize: 16.0,
                    fontWeight: FontWeight.w800,
                    color: _kTextPrimary,
                  ),
                ),
              ),
            ),
            ListTile(
              key: const ValueKey('photo_source_gallery_btn'),
              leading: const CircleAvatar(
                backgroundColor: _kPrimaryLight,
                child: Icon(Icons.photo_library_rounded, color: _kPrimary),
              ),
              title: const Text(
                'Choose from Gallery',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
              onTap: () => Navigator.of(ctx).pop(ImageSource.gallery),
            ),
            ListTile(
              key: const ValueKey('photo_source_camera_btn'),
              leading: const CircleAvatar(
                backgroundColor: _kPrimaryLight,
                child: Icon(Icons.camera_alt_rounded, color: _kPrimary),
              ),
              title: const Text(
                'Take Photo with Camera',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
              onTap: () => Navigator.of(ctx).pop(ImageSource.camera),
            ),
          ],
        ),
      ),
    ),
  );

  if (source == null || !context.mounted) return null;

  Uint8List pickedBytes;
  String pickedFileName;
  String? pickedFilePath;
  try {
    if (pickProfileImage != null) {
      final result = await pickProfileImage(source);
      if (result == null) return null;
      pickedBytes = result.bytes;
      pickedFileName = result.fileName;
    } else {
      final picked = await ImagePicker().pickImage(
        source: source,
        maxWidth: 1024,
        maxHeight: 1024,
        imageQuality: 88,
      );
      if (picked == null) return null;
      pickedBytes = await picked.readAsBytes();
      pickedFileName = picked.name;
      pickedFilePath = picked.path;
    }
  } catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Could not pick photo: $e'),
          backgroundColor: _kRed,
        ),
      );
    }
    return null;
  }

  if (!context.mounted) return null;

  // Automatically remove the background on device so the updated profile
  // photo is already clean and transparent across posters & designer frames.
  onUploadingChanged(true);
  ({Uint8List bytes, bool removedBackground}) cutout;
  try {
    cutout =
        await (removeProfileBackground ??
            BackgroundRemoverService.instance.removeBackgroundOrFallback)(
          originalBytes: pickedBytes,
          filePath: pickedFilePath,
        );
  } finally {
    onUploadingChanged(false);
  }
  if (!context.mounted) return null;

  final processedBytes = cutout.bytes;
  final processedFileName = cutout.removedBackground
      ? BackgroundRemoverService.ensurePngFileName(pickedFileName)
      : pickedFileName;

  final squareCropped = _cropProfilePhotoSquare(
    processedBytes,
    processedFileName,
    forcePng: cutout.removedBackground,
  );
  var useSquareCrop = true;
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setDialogState) {
        final previewBytes = useSquareCrop
            ? squareCropped.bytes
            : processedBytes;
        return AlertDialog(
          key: const ValueKey('profile_photo_preview_dialog'),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20.0),
          ),
          title: const Text(
            'Preview Profile Photo',
            style: TextStyle(
              fontSize: 16.5,
              fontWeight: FontWeight.w800,
              color: _kTextPrimary,
            ),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 150.0,
                height: 150.0,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: _kPrimary, width: 3.0),
                ),
                child: ClipOval(
                  child: Image.memory(
                    previewBytes,
                    fit: BoxFit.cover,
                    gaplessPlayback: true,
                  ),
                ),
              ),
              const SizedBox(height: 12.0),
              FilterChip(
                key: const ValueKey('profile_photo_square_crop_toggle'),
                label: const Text('Square Crop'),
                selected: useSquareCrop,
                selectedColor: _kPrimaryLight,
                checkmarkColor: _kPrimary,
                onSelected: (selected) =>
                    setDialogState(() => useSquareCrop = selected),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text(
                'Cancel',
                style: TextStyle(color: _kTextSecondary),
              ),
            ),
            ElevatedButton(
              key: const ValueKey('profile_photo_save_btn'),
              style: ElevatedButton.styleFrom(
                backgroundColor: _kPrimary,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10.0),
                ),
              ),
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Save Photo'),
            ),
          ],
        );
      },
    ),
  );

  if (confirmed != true || !context.mounted) return null;

  final uploadBytes = useSquareCrop ? squareCropped.bytes : processedBytes;
  final uploadFileName = useSquareCrop
      ? squareCropped.fileName
      : processedFileName;

  onUploadingChanged(true);
  try {
    final updated = await authService.updateProfilePhoto(
      userId: user.userId,
      imageBytes: uploadBytes,
      fileName: uploadFileName,
    );
    PaintingBinding.instance.imageCache.clear();
    PaintingBinding.instance.imageCache.clearLiveImages();
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Profile photo updated!'),
          backgroundColor: _kGreen,
        ),
      );
    }
    return updated;
  } catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Failed to update profile photo: $e'),
          backgroundColor: _kRed,
        ),
      );
    }
    return null;
  } finally {
    onUploadingChanged(false);
  }
}

class _DefaultAvatar extends StatelessWidget {
  const _DefaultAvatar({required this.name});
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
      child: Center(
        child: Text(
          initials.isEmpty ? '?' : initials,
          style: const TextStyle(
            fontSize: 24.0,
            fontWeight: FontWeight.w800,
            color: _kPrimary,
          ),
        ),
      ),
    );
  }
}

class _SectionCard extends StatelessWidget {
  const _SectionCard({super.key, required this.title, required this.children});
  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16.0),
      child: Container(
        decoration: BoxDecoration(
          color: _kSurface,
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
              padding: const EdgeInsets.fromLTRB(16.0, 14.0, 16.0, 10.0),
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
                ],
              ),
            ),
            const Divider(height: 1, color: _kBorder),
            ...children,
          ],
        ),
      ),
    );
  }
}

class _SupportRow extends StatelessWidget {
  const _SupportRow({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.isLast = false,
  });
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool isLast;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: 16.0,
              vertical: 12.0,
            ),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(7.0),
                  decoration: BoxDecoration(
                    color: _kPrimaryLight,
                    borderRadius: BorderRadius.circular(8.0),
                  ),
                  child: Icon(icon, color: _kPrimary, size: 16.0),
                ),
                const SizedBox(width: 12.0),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: _kTextPrimary,
                    ),
                  ),
                ),
                const Icon(
                  Icons.chevron_right_rounded,
                  color: _kTextSecondary,
                  size: 20.0,
                ),
              ],
            ),
          ),
        ),
        if (!isLast) const Divider(height: 1, indent: 16.0, color: _kBorder),
      ],
    );
  }
}

class _LangChip extends StatelessWidget {
  const _LangChip({
    required this.label,
    required this.code,
    required this.isSelected,
    required this.onTap,
  });
  final String label;
  final String code;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      key: ValueKey('lang_chip_$code'),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10.0, vertical: 5.0),
        decoration: BoxDecoration(
          color: isSelected ? _kPrimary : _kSurface,
          borderRadius: BorderRadius.circular(20.0),
          border: Border.all(color: isSelected ? _kPrimary : _kBorder),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11.0,
            fontWeight: FontWeight.w700,
            color: isSelected ? Colors.white : _kTextSecondary,
          ),
        ),
      ),
    );
  }
}
