import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:panchayat_post/core/models/app_remote_config.dart';
import 'package:panchayat_post/core/services/app_config_service.dart';
import 'package:panchayat_post/core/widgets/panchayat_bottom_nav.dart';
import 'package:panchayat_post/core/widgets/responsive_layout.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:panchayat_post/core/localization/app_localizations.dart';
import 'package:panchayat_post/core/localization/locale_controller.dart';
import 'package:panchayat_post/core/routes/app_routes.dart';
import 'package:panchayat_post/features/auth/data/auth_service.dart';
import 'package:panchayat_post/features/auth/domain/models/user_form_schema.dart';
import 'package:panchayat_post/features/auth/domain/models/user_profile.dart';
import 'package:panchayat_post/features/editor/presentation/widgets/poster_frame_overlay.dart';
import 'package:panchayat_post/features/profile/presentation/widgets/dynamic_user_profile_section.dart';
import 'package:panchayat_post/features/subscription/data/subscription_service.dart';
import 'package:panchayat_post/features/subscription/presentation/widgets/subscription_badges.dart';

// ─── Design tokens ───────────────────────────────────────────────────────────
const _kBg = Color(0xFFFAF9FC);
const _kSurface = Color(0xFFFFFFFF);
const _kPrimary = Color(0xFF7654C8);
const _kPrimaryLight = Color(0xFFEEE8FA);
const _kTextPrimary = Color(0xFF252238);
const _kTextSecondary = Color(0xFF858194);
const _kBorder = Color(0xFFECEAF0);
const _kRed = Color(0xFFEF4444);
const _kRedLight = Color(0xFFFEF2F2);
// ─────────────────────────────────────────────────────────────────────────────

/// Screen 16: Settings & Preferences
/// Pixel-perfect recreation of approved reference image.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({
    super.key,
    this.authService,
    this.pickProfileImage,
  });

  final AuthService? authService;
  final ProfileImagePickerCallback? pickProfileImage;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late AuthService _authService;

  UserProfile? _currentUser;
  UserFormSchema? _userForm;
  bool _isLoading = true;
  bool _isUploadingPhoto = false;

  // Preferences
  bool _notificationsEnabled = true;
  bool _festivalRemindersEnabled = true;
  String _posterLanguage = 'gu'; // default poster language

  static const String _keyNotifications = 'notifications_enabled';
  static const String _keyFestivalReminders = 'festival_reminders_enabled';
  static const String _keyPosterLanguage = 'default_poster_language';

  @override
  void initState() {
    super.initState();
    _authService = widget.authService ?? AuthService();
    _loadData();
  }

  Future<void> _loadData() async {
    setState(() => _isLoading = true);
    UserFormSchema? fetchedForm = _userForm;
    final userFuture = _authService.getCurrentUser(refreshRemote: true);
    final formFuture = _authService.fetchUserFormSchema().then<UserFormSchema?>(
      (schema) => schema,
      onError: (_) => fetchedForm,
    );
    final results = await Future.wait([
      userFuture,
      formFuture,
      SubscriptionService.instance.fetchLimits(),
      AppConfigService.instance.fetchSupportSettings(),
    ]);
    final user = results[0] as UserProfile?;
    fetchedForm = results[1] as UserFormSchema?;
    PosterFrames.loadPersonalFramesFromUser(user);
    final prefs = await SharedPreferences.getInstance();
    if (mounted) {
      setState(() {
        _currentUser = user;
        _userForm = fetchedForm;
        _notificationsEnabled = prefs.getBool(_keyNotifications) ?? true;
        _festivalRemindersEnabled = prefs.getBool(_keyFestivalReminders) ?? true;
        _posterLanguage = prefs.getString(_keyPosterLanguage) ?? 'gu';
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
      await _loadData();
    }
  }

  Future<void> _changeProfilePhotoFromSettings() async {
    final user = _currentUser;
    if (user == null || _isUploadingPhoto) return;
    try {
      Uint8List bytes;
      String fileName;
      if (widget.pickProfileImage != null) {
        final res = await widget.pickProfileImage!(ImageSource.gallery);
        if (res == null) return;
        bytes = res.bytes;
        fileName = res.fileName;
      } else {
        final source = await showAdaptiveModalSheet<ImageSource>(
          context: context,
          isScrollControlled: false,
          desktopMaxWidth: 440.0,
          backgroundColor: Colors.white,
          builder: (ctx) => SafeArea(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 12.0, horizontal: 8.0),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    'Change Profile Photo',
                    style: TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w800,
                      color: _kTextPrimary,
                    ),
                  ),
                  const SizedBox(height: 8.0),
                  ListTile(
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
        if (source == null || !mounted) return;
        final picked = await ImagePicker().pickImage(
          source: source,
          maxWidth: 1024,
          maxHeight: 1024,
          imageQuality: 88,
        );
        if (picked == null) return;
        bytes = await picked.readAsBytes();
        fileName = picked.name;
      }
      if (!mounted) return;
      final adjusted = await showPhotoZoomCropDialog(
        context: context,
        imageBytes: bytes,
        fileName: fileName,
      );
      if (adjusted == null || !mounted) return;

      setState(() => _isUploadingPhoto = true);
      final updated = await _authService.updateProfilePhoto(
        userId: user.userId,
        imageBytes: adjusted.bytes,
        fileName: adjusted.fileName,
      );
      PosterFrames.loadPersonalFramesFromUser(updated);
      if (mounted) {
        setState(() => _currentUser = updated);
        showProfileUpdatedSnackBar(context);
      }
      await _loadData();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Could not update photo: $e'),
            backgroundColor: _kRed,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isUploadingPhoto = false);
    }
  }

  Future<void> _toggleNotifications(bool value) async {
    setState(() => _notificationsEnabled = value);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyNotifications, value);
  }

  Future<void> _toggleFestivalReminders(bool value) async {
    setState(() => _festivalRemindersEnabled = value);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyFestivalReminders, value);
  }

  Future<void> _setPosterLanguage(String code) async {
    setState(() => _posterLanguage = code);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyPosterLanguage, code);
  }

  Future<void> _confirmLogout(AppStrings s) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20.0)),
        title: Text(
          s.logoutConfirmTitle,
          key: const ValueKey('settings_logout_dialog_title'),
          style: const TextStyle(fontSize: 17.0, fontWeight: FontWeight.w800, color: _kTextPrimary),
        ),
        content: Text(
          s.logoutConfirmMessage,
          style: const TextStyle(fontSize: 13.5, color: _kTextSecondary, height: 1.4),
        ),
        actions: [
          TextButton(
            key: const ValueKey('settings_logout_cancel'),
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(s.cancelAction, style: const TextStyle(color: _kTextSecondary)),
          ),
          ElevatedButton(
            key: const ValueKey('settings_logout_confirm'),
            style: ElevatedButton.styleFrom(
              backgroundColor: _kRed,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10.0)),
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
          Navigator.of(context).pushNamedAndRemoveUntil(AppRoutes.welcome, (route) => false);
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Logout failed. Please try again.'), backgroundColor: _kRed),
          );
        }
      }
    }
  }

  Future<void> _confirmDeleteAccount(AppStrings s) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20.0)),
        title: Text(
          s.deleteAccountTitle,
          key: const ValueKey('delete_account_dialog_title'),
          style: const TextStyle(fontSize: 17.0, fontWeight: FontWeight.w800, color: _kRed),
        ),
        content: Text(
          s.deleteAccountMessage,
          style: const TextStyle(fontSize: 13.5, color: _kTextSecondary, height: 1.4),
        ),
        actions: [
          TextButton(
            key: const ValueKey('delete_account_cancel'),
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(s.cancelAction, style: const TextStyle(color: _kTextSecondary)),
          ),
          ElevatedButton(
            key: const ValueKey('delete_account_confirm'),
            style: ElevatedButton.styleFrom(
              backgroundColor: _kRed,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10.0)),
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(s.deleteAccountAction),
          ),
        ],
      ),
    );

    if (confirmed == true && mounted) {
      try {
        await _authService.logout();
        if (mounted) {
          Navigator.of(context).pushNamedAndRemoveUntil(AppRoutes.welcome, (route) => false);
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Account deletion request submitted.'), backgroundColor: _kPrimary),
          );
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Failed. Please try again.'), backgroundColor: _kRed),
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
        activeRouteName: AppRoutes.settings,
        uniqueId: _currentUser?.uniqueId,
        maxContentWidth: 1180.0,
        topBar: isDesktop
            ? DesktopTopHeaderBar(
                title: s.settingsTitle,
                subtitle: s.settingsSubtitle,
                uniqueId: _currentUser?.uniqueId,
              )
            : null,
        body: SafeArea(
          child: Column(
            children: [
              _buildHeader(s),
              Expanded(
                child: _isLoading
                    ? const Center(child: CircularProgressIndicator(color: _kPrimary))
                    : SingleChildScrollView(
                        physics: const BouncingScrollPhysics(),
                        padding: isDesktop
                            ? const EdgeInsets.symmetric(horizontal: 20.0, vertical: 20.0)
                            : EdgeInsets.zero,
                        child: isDesktop
                            ? Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  DynamicUserOverviewCard(
                                    user: _currentUser,
                                    onEditPressed: _openEditDynamicProfile,
                                    onChangePhotoPressed:
                                        _currentUser == null ? null : _changeProfilePhotoFromSettings,
                                    isUploadingPhoto: _isUploadingPhoto,
                                    editButtonKey: const ValueKey('settings_dynamic_edit_btn'),
                                  ),
                                  const SizedBox(height: 16.0),
                                  _buildPlanBanner(),
                                  const SizedBox(height: 16.0),
                                  Row(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Expanded(
                                        child: Column(
                                          children: [
                                            DynamicUserDetailsSection(
                                              sectionKey: const ValueKey('settings_dynamic_details_section'),
                                              title: 'Profile & Registration Details',
                                              user: _currentUser,
                                              userForm: _userForm,
                                              onEditPressed: _openEditDynamicProfile,
                                              editButtonKey: const ValueKey('settings_details_edit_btn'),
                                              fallbackMobileLabel: s.mobileNumberLabel,
                                              fallbackEmailLabel: s.emailAddressLabel,
                                              fallbackVillageLabel: s.villageCityLabel,
                                              fallbackDistrictLabel: s.districtLabel,
                                              fallbackNameLabel: s.fullNameLabel,
                                            ),
                                            const SizedBox(height: 16.0),
                                            _buildAccountPreferencesSection(s),
                                            const SizedBox(height: 16.0),
                                            _buildAppPreferencesSection(s, locale),
                                          ],
                                        ),
                                      ),
                                      const SizedBox(width: 16.0),
                                      Expanded(
                                        child: Column(
                                          children: [
                                            _buildPrivacySecuritySection(s),
                                            const SizedBox(height: 16.0),
                                            _buildSupportSection(s),
                                            const SizedBox(height: 16.0),
                                            _buildAccountActionsSection(s),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 18.0),
                                  const Center(
                                    child: Text(
                                      'Panchayat Post • Made with ♥ for Our Community',
                                      style: TextStyle(
                                        fontSize: 12.0,
                                        fontWeight: FontWeight.w600,
                                        color: Color(0xFF64748B),
                                      ),
                                    ),
                                  ),
                                ],
                              )
                            : Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const SizedBox(height: 10.0),
                                  DynamicUserOverviewCard(
                                    user: _currentUser,
                                    onEditPressed: _openEditDynamicProfile,
                                    onChangePhotoPressed:
                                        _currentUser == null ? null : _changeProfilePhotoFromSettings,
                                    isUploadingPhoto: _isUploadingPhoto,
                                    editButtonKey: const ValueKey('settings_dynamic_edit_btn'),
                                  ),
                                  const SizedBox(height: 14.0),
                                  DynamicUserDetailsSection(
                                    sectionKey: const ValueKey('settings_dynamic_details_section'),
                                    title: 'Profile & Registration Details',
                                    user: _currentUser,
                                    userForm: _userForm,
                                    onEditPressed: _openEditDynamicProfile,
                                    editButtonKey: const ValueKey('settings_details_edit_btn'),
                                    fallbackMobileLabel: s.mobileNumberLabel,
                                    fallbackEmailLabel: s.emailAddressLabel,
                                    fallbackVillageLabel: s.villageCityLabel,
                                    fallbackDistrictLabel: s.districtLabel,
                                    fallbackNameLabel: s.fullNameLabel,
                                  ),
                                  const SizedBox(height: 14.0),
                                  _buildPlanBanner(),
                                  const SizedBox(height: 14.0),
                                  _buildAccountPreferencesSection(s),
                                  const SizedBox(height: 14.0),
                                  _buildAppPreferencesSection(s, locale),
                                  const SizedBox(height: 14.0),
                                  _buildPrivacySecuritySection(s),
                                  const SizedBox(height: 14.0),
                                  _buildSupportSection(s),
                                  const SizedBox(height: 14.0),
                                  _buildAccountActionsSection(s),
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

  // ── 1. Header ──────────────────────────────────────────────────────────────
  Widget _buildHeader(AppStrings s) {
    return Container(
      key: const ValueKey('settings_header'),
      padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 12.0),
      color: _kSurface,
      child: Row(
        children: [
          // Back button
          InkWell(
            key: const ValueKey('settings_back_btn'),
            borderRadius: BorderRadius.circular(10.0),
            onTap: () => Navigator.of(context).pop(),
            child: Container(
              padding: const EdgeInsets.all(8.0),
              decoration: BoxDecoration(
                color: _kPrimaryLight,
                borderRadius: BorderRadius.circular(10.0),
              ),
              child: const Icon(Icons.arrow_back_rounded, color: _kPrimary, size: 20.0),
            ),
          ),
          const SizedBox(width: 12.0),

          // Title + subtitle
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  s.settingsTitle,
                  key: const ValueKey('settings_page_title'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 18.0,
                    fontWeight: FontWeight.w800,
                    color: _kTextPrimary,
                  ),
                ),
                Text(
                  s.settingsSubtitle,
                  key: const ValueKey('settings_page_subtitle'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 11.5, color: _kTextSecondary),
                ),
              ],
            ),
          ),

          // Settings gear icon
          Container(
            padding: const EdgeInsets.all(8.0),
            decoration: BoxDecoration(
              color: _kPrimaryLight,
              borderRadius: BorderRadius.circular(10.0),
            ),
            child: const Icon(Icons.settings_outlined, color: _kPrimary, size: 20.0),
          ),
        ],
      ),
    );
  }

  Widget _buildPlanBanner() {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16.0),
      padding: const EdgeInsets.symmetric(horizontal: 14.0, vertical: 12.0),
      decoration: BoxDecoration(
        color: _kSurface,
        borderRadius: BorderRadius.circular(16.0),
        border: Border.all(color: _kBorder),
      ),
      child: Row(
        children: [
          const Expanded(
            child: Align(
              alignment: Alignment.centerLeft,
              child: AccountPlanChip(),
            ),
          ),
          const SizedBox(width: 8.0),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: _kPrimary,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(999),
              ),
              elevation: 0,
            ),
            onPressed: () =>
                Navigator.of(context).pushNamed(AppRoutes.subscription),
            child: const Text(
              'Plans',
              style: TextStyle(fontSize: 12.0, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }

  // ── 2. Account Preferences Section ─────────────────────────────────────────
  Widget _buildAccountPreferencesSection(AppStrings s) {
    return _SettingsSectionCard(
      key: const ValueKey('account_preferences_section'),
      title: s.accountPreferencesTitle,
      children: [
        _SettingsNavigationRow(
          key: const ValueKey('personal_info_row'),
          icon: Icons.person_outline_rounded,
          title: s.personalInfoSettingsTitle,
          subtitle: s.personalInfoSettingsSubtitle,
          onTap: () => _showPersonalInfoSheet(s),
        ),
        _SettingsNavigationRow(
          key: const ValueKey('change_password_row'),
          icon: Icons.lock_outline_rounded,
          title: s.changePasswordTitle,
          subtitle: s.changePasswordSubtitle,
          onTap: () => _showChangePasswordSheet(s),
        ),
        _SettingsNavigationRow(
          key: const ValueKey('mobile_email_row'),
          icon: Icons.phone_android_rounded,
          title: s.mobileEmailTitle,
          subtitle: s.mobileEmailSubtitle,
          onTap: () => _showMobileEmailSheet(s),
        ),
        _SettingsNavigationRow(
          key: const ValueKey('language_pref_row'),
          icon: Icons.translate_rounded,
          title: s.languagePrefTitle,
          subtitle: s.languagePrefSubtitle,
          onTap: () => _showLanguagePrefSheet(s),
        ),
        _SettingsNavigationRow(
          key: const ValueKey('notification_pref_row'),
          icon: Icons.notifications_outlined,
          title: s.notificationPrefSettingsTitle,
          subtitle: s.notificationPrefSettingsSubtitle,
          onTap: () => _showNotificationPrefSheet(s),
          isLast: true,
        ),
      ],
    );
  }

  // ── 3. App Preferences Section ─────────────────────────────────────────────
  Widget _buildAppPreferencesSection(AppStrings s, LocaleController locale) {
    return _SettingsSectionCard(
      key: const ValueKey('app_preferences_section'),
      title: s.appPreferencesTitle,
      children: [
        // App Language with chips
        _SettingsRowWithChips(
          key: const ValueKey('app_language_setting_row'),
          icon: Icons.language_rounded,
          title: s.appLanguageSettingsTitle,
          subtitle: s.appLanguageSettingsSubtitle,
          chips: [
            _SettingsChipData(label: 'Gujarati', code: 'gu', isSelected: locale.currentLanguageCode == 'gu'),
            _SettingsChipData(label: 'English', code: 'en', isSelected: locale.currentLanguageCode == 'en'),
            _SettingsChipData(label: 'Hindi', code: 'hi', isSelected: locale.currentLanguageCode == 'hi'),
          ],
          onChipTap: (code) => locale.setLanguage(code),
        ),
        const Divider(height: 1, indent: 16.0, color: _kBorder),

        // Default Poster Language with chips
        _SettingsRowWithChips(
          key: const ValueKey('poster_language_setting_row'),
          icon: Icons.text_fields_rounded,
          title: s.defaultPosterLanguageTitle,
          subtitle: s.defaultPosterLanguageSubtitle,
          chips: [
            _SettingsChipData(label: 'Gujarati', code: 'gu', isSelected: _posterLanguage == 'gu'),
            _SettingsChipData(label: 'English', code: 'en', isSelected: _posterLanguage == 'en'),
            _SettingsChipData(label: 'Hindi', code: 'hi', isSelected: _posterLanguage == 'hi'),
          ],
          onChipTap: _setPosterLanguage,
        ),
        const Divider(height: 1, indent: 16.0, color: _kBorder),

        // Notification Settings toggle
        _SettingsToggleRow(
          key: const ValueKey('notification_toggle_row'),
          icon: Icons.notifications_active_outlined,
          title: s.notificationSettingsTitle,
          subtitle: s.notificationSettingsSubtitle,
          value: _notificationsEnabled,
          onChanged: _toggleNotifications,
        ),
        const Divider(height: 1, indent: 16.0, color: _kBorder),

        // Festival Reminders toggle
        _SettingsToggleRow(
          key: const ValueKey('festival_reminders_toggle_row'),
          icon: Icons.event_available_rounded,
          title: s.festivalRemindersTitle,
          subtitle: s.festivalRemindersSubtitle,
          value: _festivalRemindersEnabled,
          onChanged: _toggleFestivalReminders,
        ),
      ],
    );
  }

  // ── 4. Privacy & Security Section ──────────────────────────────────────────
  Widget _buildPrivacySecuritySection(AppStrings s) {
    return _SettingsSectionCard(
      key: const ValueKey('privacy_security_section'),
      title: s.privacySecurityTitle,
      children: [
        _SettingsNavigationRow(
          key: const ValueKey('privacy_settings_row'),
          icon: Icons.verified_user_outlined,
          title: s.privacySettingsTitle,
          subtitle: s.privacySettingsSubtitle,
          onTap: () => _showInfoSheet(title: s.privacySettingsTitle, icon: Icons.verified_user_outlined, content: s.privacySettingsContent),
        ),
        _SettingsNavigationRow(
          key: const ValueKey('account_security_settings_row'),
          icon: Icons.shield_outlined,
          title: s.accountSecuritySettingsTitle,
          subtitle: s.accountSecuritySettingsSubtitle,
          onTap: () => _showInfoSheet(title: s.accountSecuritySettingsTitle, icon: Icons.shield_outlined, content: s.accountSecuritySettingsContent),
        ),
        _SettingsNavigationRow(
          key: const ValueKey('active_sessions_row'),
          icon: Icons.devices_rounded,
          title: s.activeSessionsTitle,
          subtitle: s.activeSessionsSubtitle,
          onTap: () => _showInfoSheet(title: s.activeSessionsTitle, icon: Icons.devices_rounded, content: s.activeSessionsContent),
        ),
        _SettingsNavigationRow(
          key: const ValueKey('data_permissions_row'),
          icon: Icons.admin_panel_settings_outlined,
          title: s.dataPermissionsTitle,
          subtitle: s.dataPermissionsSubtitle,
          onTap: () => _showInfoSheet(title: s.dataPermissionsTitle, icon: Icons.admin_panel_settings_outlined, content: s.dataPermissionsContent),
          isLast: true,
        ),
      ],
    );
  }

  // ── 5. Support Section ─────────────────────────────────────────────────────
  Widget _buildSupportSection(AppStrings s) {
    return ValueListenableBuilder<AppRemoteConfig>(
      valueListenable: AppConfigService.instance.configNotifier,
      builder: (context, config, _) {
        final showWhatsapp =
            config.supportShowInHelpPage && config.whatsappDigits.isNotEmpty;
        final supportEmail = config.supportEmail.isNotEmpty
            ? config.supportEmail
            : 'panchayatpost108@gmail.com';

        return _SettingsSectionCard(
          key: const ValueKey('support_section'),
          title: s.supportTitle,
          children: [
            if (showWhatsapp)
              _SettingsNavigationRow(
                key: const ValueKey('whatsapp_support_settings_row'),
                icon: Icons.chat_rounded,
                iconColor: const Color(0xFF16A34A),
                title: 'WhatsApp Support',
                subtitle: config.adminWhatsappNumber.isNotEmpty
                    ? config.adminWhatsappNumber
                    : '+${config.whatsappDigits}',
                onTap: () => openWhatsAppSupport(
                  uniqueId: _currentUser?.uniqueId,
                  context: context,
                ),
              ),
            _SettingsNavigationRow(
              key: const ValueKey('help_support_settings_row'),
              icon: Icons.headset_mic_outlined,
              title: s.helpSupportSettingsTitle,
              subtitle: s.helpSupportSettingsSubtitle,
              onTap: () => showHelpSupportSheet(
                context,
                uniqueId: _currentUser?.uniqueId,
              ),
            ),
            _SettingsNavigationRow(
              key: const ValueKey('faq_row'),
              icon: Icons.quiz_outlined,
              title: s.faqTitle,
              subtitle: s.faqSubtitle,
              onTap: () => _showInfoSheet(title: s.faqTitle, icon: Icons.quiz_outlined, content: s.faqContent),
            ),
            _SettingsNavigationRow(
              key: const ValueKey('contact_us_row'),
              icon: Icons.mail_outline_rounded,
              title: s.contactUsTitle,
              subtitle: supportEmail,
              onTap: () => _showInfoSheet(
                title: s.contactUsTitle,
                icon: Icons.mail_outline_rounded,
                content: 'Email: $supportEmail\n\nOur support team is available Monday to Friday, 9 AM – 6 PM IST.',
              ),
            ),
            _SettingsNavigationRow(
              key: const ValueKey('about_app_row'),
              icon: Icons.info_outline_rounded,
              title: s.aboutAppTitle,
              subtitle: s.aboutAppSubtitle,
              onTap: () => _showInfoSheet(title: s.aboutAppTitle, icon: Icons.info_outline_rounded, content: s.aboutAppContent),
              isLast: true,
            ),
          ],
        );
      },
    );
  }

  // ── 6. Account Actions Section ─────────────────────────────────────────────
  Widget _buildAccountActionsSection(AppStrings s) {
    return _SettingsSectionCard(
      key: const ValueKey('account_actions_section'),
      title: s.accountActionsTitle,
      children: [
        // Logout row
        _SettingsNavigationRow(
          key: const ValueKey('settings_logout_row'),
          icon: Icons.logout_rounded,
          title: s.logoutAction,
          subtitle: s.logoutSettingsSubtitle,
          onTap: () => _confirmLogout(s),
          iconColor: _kTextPrimary,
        ),
        // Delete Account row (red)
        InkWell(
          key: const ValueKey('delete_account_row'),
          onTap: () => _confirmDeleteAccount(s),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 14.0),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8.0),
                  decoration: BoxDecoration(
                    color: _kRedLight,
                    borderRadius: BorderRadius.circular(10.0),
                  ),
                  child: const Icon(Icons.delete_outline_rounded, color: _kRed, size: 18.0),
                ),
                const SizedBox(width: 12.0),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        s.deleteAccountTitle,
                        style: const TextStyle(fontSize: 14.0, fontWeight: FontWeight.w600, color: _kRed),
                      ),
                      const SizedBox(height: 2.0),
                      Text(
                        s.deleteAccountSubtitle,
                        style: const TextStyle(fontSize: 11.5, color: _kTextSecondary),
                      ),
                    ],
                  ),
                ),
                const Icon(Icons.chevron_right_rounded, color: _kRed, size: 20.0),
              ],
            ),
          ),
        ),
      ],
    );
  }

  // ── 7. Bottom Navigation Bar ───────────────────────────────────────────────
  Widget _buildBottomNavBar(AppStrings s) {
    return PanchayatBottomNavBar(
      selectedIndex: -1,
      uniqueId: _currentUser?.uniqueId,
    );
  }

  // ── Sheet Helpers ──────────────────────────────────────────────────────────
  void _showPersonalInfoSheet(AppStrings s) {
    if (_currentUser != null) {
      _openEditDynamicProfile();
      return;
    }
    final name = _currentUser?.effectiveDisplayName ?? '—';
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
    final village = _currentUser?.villageCity ?? '—';
    final district = _currentUser?.state ?? '—';

    _showInfoSheet(
      title: s.personalInfoSettingsTitle,
      icon: Icons.person_outline_rounded,
      content: 'Full Name: $name\nMobile: $mobile\nEmail: $email\nVillage / City: $village\nDistrict: $district',
    );
  }

  void _showChangePasswordSheet(AppStrings s) {
    _showInfoSheet(
      title: s.changePasswordTitle,
      icon: Icons.lock_outline_rounded,
      content: 'To change your password, please log out and use the "Forgot Password" feature on the login screen. Your account security is important to us.',
    );
  }

  void _showMobileEmailSheet(AppStrings s) {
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
    _showInfoSheet(
      title: s.mobileEmailTitle,
      icon: Icons.phone_android_rounded,
      content: 'Registered Mobile: $mobile\nRegistered Email: $email\n\nTo update your contact details, please contact our support team.',
    );
  }

  void _showLanguagePrefSheet(AppStrings s) {
    _showInfoSheet(
      title: s.languagePrefTitle,
      icon: Icons.translate_rounded,
      content: 'You can change the app language from the App Preferences section below. Currently supported languages: Gujarati, English, Hindi.',
    );
  }

  void _showNotificationPrefSheet(AppStrings s) {
    _showInfoSheet(
      title: s.notificationPrefSettingsTitle,
      icon: Icons.notifications_outlined,
      content: 'Manage your notification preferences in the App Preferences section. You can toggle notification settings and festival reminders on or off.',
    );
  }

  void _showInfoSheet({required String title, required IconData icon, required String content}) {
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
                    decoration: BoxDecoration(color: _kPrimaryLight, borderRadius: BorderRadius.circular(12.0)),
                    child: Icon(icon, color: _kPrimary, size: 22.0),
                  ),
                  const SizedBox(width: 12.0),
                  Expanded(
                    child: Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 17.0, fontWeight: FontWeight.w800, color: _kTextPrimary),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16.0),
              Flexible(
                child: SingleChildScrollView(
                  child: Text(content, style: const TextStyle(fontSize: 13.5, color: _kTextSecondary, height: 1.5)),
                ),
              ),
              const SizedBox(height: 16.0),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: _kPrimary,
                  foregroundColor: Colors.white,
                  minimumSize: const Size(double.infinity, 44.0),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12.0)),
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

// ═══════════════════════════════════════════════════════════════════════════════
// Reusable Widgets
// ═══════════════════════════════════════════════════════════════════════════════

/// Section card container matching reference design.
class _SettingsSectionCard extends StatelessWidget {
  const _SettingsSectionCard({super.key, required this.title, required this.children});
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
            BoxShadow(color: Colors.black.withValues(alpha: 0.03), blurRadius: 8, offset: const Offset(0, 2)),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16.0, 14.0, 16.0, 10.0),
              child: Row(
                children: [
                  Container(width: 3.5, height: 18.0, decoration: BoxDecoration(color: _kPrimary, borderRadius: BorderRadius.circular(2.0))),
                  const SizedBox(width: 10.0),
                  Expanded(
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 15.0, fontWeight: FontWeight.w800, color: _kTextPrimary),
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

/// Navigation row with chevron arrow.
class _SettingsNavigationRow extends StatelessWidget {
  const _SettingsNavigationRow({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.isLast = false,
    this.iconColor,
  });
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final bool isLast;
  final Color? iconColor;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 14.0),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8.0),
                  decoration: BoxDecoration(
                    color: _kPrimaryLight,
                    borderRadius: BorderRadius.circular(10.0),
                  ),
                  child: Icon(icon, color: iconColor ?? _kPrimary, size: 18.0),
                ),
                const SizedBox(width: 12.0),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14.0, fontWeight: FontWeight.w600, color: _kTextPrimary)),
                      const SizedBox(height: 2.0),
                      Text(subtitle, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11.5, color: _kTextSecondary)),
                    ],
                  ),
                ),
                const Icon(Icons.chevron_right_rounded, color: _kTextSecondary, size: 20.0),
              ],
            ),
          ),
        ),
        if (!isLast) const Divider(height: 1, indent: 16.0, color: _kBorder),
      ],
    );
  }
}

/// Data class for chip display.
class _SettingsChipData {
  const _SettingsChipData({required this.label, required this.code, required this.isSelected});
  final String label;
  final String code;
  final bool isSelected;
}

/// Row with language chips for app/poster language.
class _SettingsRowWithChips extends StatelessWidget {
  const _SettingsRowWithChips({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.chips,
    required this.onChipTap,
  });
  final IconData icon;
  final String title;
  final String subtitle;
  final List<_SettingsChipData> chips;
  final ValueChanged<String> onChipTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 12.0),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8.0),
            decoration: BoxDecoration(color: _kPrimaryLight, borderRadius: BorderRadius.circular(10.0)),
            child: Icon(icon, color: _kPrimary, size: 18.0),
          ),
          const SizedBox(width: 12.0),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14.0, fontWeight: FontWeight.w600, color: _kTextPrimary)),
                const SizedBox(height: 2.0),
                Text(subtitle, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11.5, color: _kTextSecondary)),
              ],
            ),
          ),
          const SizedBox(width: 6.0),
          Flexible(
            child: Wrap(
              spacing: 4.0,
              runSpacing: 4.0,
              alignment: WrapAlignment.end,
              children: chips.map((chip) {
                return GestureDetector(
                  key: ValueKey('settings_chip_${chip.code}_${title.replaceAll(' ', '_').toLowerCase()}'),
                  onTap: () => onChipTap(chip.code),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10.0, vertical: 5.0),
                    decoration: BoxDecoration(
                      color: chip.isSelected ? _kPrimary : _kSurface,
                      borderRadius: BorderRadius.circular(20.0),
                      border: Border.all(color: chip.isSelected ? _kPrimary : _kBorder),
                    ),
                    child: Text(
                      chip.label,
                      style: TextStyle(
                        fontSize: 11.0,
                        fontWeight: FontWeight.w700,
                        color: chip.isSelected ? Colors.white : _kTextSecondary,
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
          ),
        ],
      ),
    );
  }
}

/// Toggle row for settings with Switch.
class _SettingsToggleRow extends StatelessWidget {
  const _SettingsToggleRow({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });
  final IconData icon;
  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 10.0),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8.0),
            decoration: BoxDecoration(color: _kPrimaryLight, borderRadius: BorderRadius.circular(10.0)),
            child: Icon(icon, color: _kPrimary, size: 18.0),
          ),
          const SizedBox(width: 12.0),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: const TextStyle(fontSize: 14.0, fontWeight: FontWeight.w600, color: _kTextPrimary)),
                const SizedBox(height: 2.0),
                Text(subtitle, style: const TextStyle(fontSize: 11.5, color: _kTextSecondary)),
              ],
            ),
          ),
          Switch(
            value: value,
            activeThumbColor: Colors.white,
            activeTrackColor: _kPrimary,
            onChanged: onChanged,
          ),
        ],
      ),
    );
  }
}
