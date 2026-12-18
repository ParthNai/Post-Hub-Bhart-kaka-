import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:image/image.dart' as img;
import 'package:panchayat_post/core/constants/app_assets.dart';
import 'package:panchayat_post/core/routes/app_routes.dart';
import 'package:panchayat_post/core/widgets/responsive_layout.dart';
import 'package:panchayat_post/core/services/background_remover_service.dart';
import 'package:panchayat_post/core/widgets/legal_dialog_helper.dart';
import 'package:panchayat_post/features/auth/data/auth_service.dart';
import 'package:panchayat_post/features/auth/domain/models/user_form_schema.dart';

/// Screen 03: Create Account / Registration Screen.
/// Driven dynamically by `GET /api/app/config/user-form`.
class CreateAccountScreen extends StatefulWidget {
  const CreateAccountScreen({
    super.key,
    this.authService,
    this.navigateToProfileSetup = false,
  });

  final AuthService? authService;
  final bool navigateToProfileSetup;

  @override
  State<CreateAccountScreen> createState() => _CreateAccountScreenState();
}

class _CreateAccountScreenState extends State<CreateAccountScreen> {
  final _formKey = GlobalKey<FormState>();

  late final AuthService _authService;

  UserFormSchema? _schema;
  bool _isLoadingSchema = true;
  String? _schemaError;

  // Controllers for systemFields and shared/category text fields
  final Map<String, TextEditingController> _controllers = {};
  final TextEditingController _confirmPinController = TextEditingController();

  // Values for non-text fields (e.g. image URLs/data URIs)
  final Map<String, String> _imageValues = {};
  final Map<String, String> _imageNames = {};
  final Map<String, String?> _fieldErrors = {};

  String? _selectedCategoryKey;

  /// For multi_select fields: map of field.key -> Set of selected values
  final Map<String, Set<String>> _multiSelectValues = {};

  /// "Other" text for allowOther multi_select fields
  final Map<String, TextEditingController> _otherControllers = {};

  /// For allowMultiple category: selected category keys
  final Set<String> _selectedCategoryKeys = {};
  bool _obscurePin = true;
  bool _obscureConfirmPin = true;

  bool _termsAccepted = false;
  bool _showTermsError = false;
  bool _isSubmitting = false;

  late final TapGestureRecognizer _termsRecognizer;
  late final TapGestureRecognizer _privacyRecognizer;

  @override
  void initState() {
    super.initState();
    _authService = widget.authService ?? AuthService();

    _termsRecognizer = TapGestureRecognizer()
      ..onTap = () =>
          LegalDialogHelper.showPolicyDialog(context, isPrivacy: false);
    _privacyRecognizer = TapGestureRecognizer()
      ..onTap = () =>
          LegalDialogHelper.showPolicyDialog(context, isPrivacy: true);

    _loadSchema();
  }

  @override
  void dispose() {
    for (final c in _controllers.values) {
      c.dispose();
    }
    for (final c in _otherControllers.values) {
      c.dispose();
    }
    _confirmPinController.dispose();
    _termsRecognizer.dispose();
    _privacyRecognizer.dispose();
    super.dispose();
  }

  TextEditingController _controllerFor(String key) {
    return _controllers.putIfAbsent(key, () => TextEditingController());
  }

  Future<void> _loadSchema() async {
    setState(() {
      _isLoadingSchema = true;
      _schemaError = null;
    });

    try {
      final schema = await _authService.fetchUserFormSchema();
      if (!mounted) return;
      setState(() {
        _schema = schema;
        _isLoadingSchema = false;
      });
    } on AuthException catch (e) {
      if (!mounted) return;
      setState(() {
        _schemaError = e.message;
        _isLoadingSchema = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _schemaError = 'Could not load registration form: $e';
        _isLoadingSchema = false;
      });
    }
  }

  UserFormCategoryDef? get _selectedCategoryDef {
    final schema = _schema;
    final key = _selectedCategoryKey;
    if (schema == null || key == null || key.isEmpty) return null;
    for (final cat in schema.categories) {
      if (cat.key == key) return cat;
    }
    return null;
  }

  void _onCategoryChanged(String? newKey) {
    if (newKey == _selectedCategoryKey) return;
    final previousCat = _selectedCategoryDef;
    if (previousCat != null) {
      for (final f in previousCat.fields) {
        _controllers[f.key]?.clear();
        _imageValues.remove(f.key);
        _imageNames.remove(f.key);
        _fieldErrors.remove(f.key);
      }
    }
    setState(() {
      _selectedCategoryKey = newKey;
      _fieldErrors.remove(_schema?.categoryField?.key ?? 'userCategory');
    });
  }

  Future<void> _pickImageForField(UserFormFieldDef field) async {
    try {
      final picker = ImagePicker();
      final picked = await picker.pickImage(
        source: ImageSource.gallery,
        maxWidth: 1024,
        maxHeight: 1024,
        imageQuality: 85,
      );
      if (picked == null) return;
      final bytes = await picked.readAsBytes();
      final lowerKey = field.key.toLowerCase();
      final isLogoOrSymbol =
          lowerKey.contains('logo') ||
          lowerKey.contains('symbol') ||
          lowerKey.contains('party');
      var uploadBytes = bytes;
      var preserveTransparency = isLogoOrSymbol;
      if (!isLogoOrSymbol) {
        final cutout = await BackgroundRemoverService.instance
            .removeBackgroundOrFallback(
              originalBytes: bytes,
              filePath: picked.path,
            );
        uploadBytes = cutout.bytes;
        preserveTransparency = cutout.removedBackground;
      }
      uploadBytes = _compressRegistrationImage(
        uploadBytes,
        preserveTransparency: preserveTransparency,
      );
      final uploadedStr = await _authService.saveProfilePhoto(
        userId: 'register_temp',
        imageBytes: uploadBytes,
        fileName: preserveTransparency
            ? 'registration_image.png'
            : 'registration_image.jpg',
      );
      if (!mounted) return;
      setState(() {
        _imageValues[field.key] = uploadedStr;
        _imageNames[field.key] = preserveTransparency
            ? BackgroundRemoverService.ensurePngFileName(picked.name)
            : picked.name;
        _fieldErrors.remove(field.key);
      });
    } on AuthException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(e.message),
          backgroundColor: const Color(0xFFDC2626),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Could not pick image: $e'),
          backgroundColor: const Color(0xFFDC2626),
        ),
      );
    }
  }

  Uint8List _compressRegistrationImage(
    List<int> imageBytes, {
    required bool preserveTransparency,
  }) {
    final decoded = img.decodeImage(Uint8List.fromList(imageBytes));
    if (decoded == null) {
      throw AuthException('The selected image could not be processed.');
    }

    Uint8List? compressed;
    var maxDimension = 512;
    for (var attempt = 0; attempt < 3; attempt++) {
      final resized =
          decoded.width > maxDimension || decoded.height > maxDimension
          ? (decoded.width >= decoded.height
                ? img.copyResize(decoded, width: maxDimension)
                : img.copyResize(decoded, height: maxDimension))
          : decoded;
      compressed = Uint8List.fromList(
        preserveTransparency
            ? img.encodePng(resized, level: 9)
            : img.encodeJpg(resized, quality: 65),
      );
      if (compressed.length <= 384 * 1024) return compressed;
      maxDimension = (maxDimension * 0.75).round();
    }
    throw AuthException(
      'Image is too large to attach. Choose a smaller image and try again.',
    );
  }

  Future<void> _handleRegister() async {
    FocusScope.of(context).unfocus();
    final schema = _schema;
    if (schema == null) return;

    setState(() {
      _fieldErrors.clear();
      _showTermsError = false;
    });

    bool isValid = _formKey.currentState?.validate() ?? false;

    // Validate image fields (which aren't TextFormFields)
    if (schema.enabled) {
      final activeCustomFields = <UserFormFieldDef>[
        ...schema.fields,
        if (_selectedCategoryDef != null) ..._selectedCategoryDef!.fields,
      ];
      for (final f in activeCustomFields) {
        if (f.type == 'image' && f.required) {
          final val = _imageValues[f.key] ?? '';
          if (val.isEmpty) {
            _fieldErrors[f.key] = '${f.label} is required';
            isValid = false;
          }
        }
      }
      if (schema.categoryField != null &&
          schema.categoryField!.required &&
          (_selectedCategoryKey == null || _selectedCategoryKey!.isEmpty)) {
        _fieldErrors[schema.categoryField!.key] =
            'Please select ${schema.categoryField!.label}';
        isValid = false;
      }
    }

    if (!_termsAccepted) {
      setState(() => _showTermsError = true);
      isValid = false;
    }

    if (!isValid) {
      setState(() {});
      return;
    }

    final name = _controllerFor('name').text.trim();
    final mobile = _controllerFor('mobile').text.trim();
    final pin = _controllerFor('pin').text;

    final customDetails = <String, dynamic>{};
    if (schema.enabled) {
      final activeFields = <UserFormFieldDef>[
        ...schema.fields,
        if (_selectedCategoryDef != null) ..._selectedCategoryDef!.fields,
      ];
      for (final f in activeFields) {
        if (f.type == 'image') {
          final imgVal = _imageValues[f.key];
          if (imgVal != null && imgVal.isNotEmpty) {
            customDetails[f.key] = imgVal;
          }
        } else if (f.type == 'multi_select') {
          final selected = List<String>.from(_multiSelectValues[f.key] ?? {});
          if (f.allowOther) {
            final other = (_otherControllers[f.key]?.text ?? '').trim();
            if (other.isNotEmpty) selected.add(other);
          }
          if (selected.isNotEmpty) customDetails[f.key] = selected;
        } else if (f.type == 'select') {
          final val = _controllerFor(f.key).text.trim();
          if (val.isNotEmpty) customDetails[f.key] = val;
        } else {
          final rawVal = _controllerFor(f.key).text.trim();
          if (rawVal.isNotEmpty) {
            if (f.type == 'number') {
              customDetails[f.key] = num.tryParse(rawVal) ?? rawVal;
            } else {
              customDetails[f.key] = rawVal;
            }
          }
        }
      }
    }

    setState(() => _isSubmitting = true);

    try {
      final user = await _authService.registerUser(
        fullName: name,
        username: mobile,
        password: pin,
        userCategory: schema.enabled
            ? (_selectedCategoryKeys.isNotEmpty
                  ? _selectedCategoryKeys.first
                  : _selectedCategoryKey)
            : null,
        userCategories: schema.enabled && _selectedCategoryKeys.isNotEmpty
            ? _selectedCategoryKeys.toList()
            : null,
        customDetails: schema.enabled && customDetails.isNotEmpty
            ? customDetails
            : null,
      );

      if (!mounted) return;
      setState(() => _isSubmitting = false);

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Account created successfully!'),
          backgroundColor: Color(0xFF16A34A),
          duration: Duration(seconds: 2),
        ),
      );

      if (widget.navigateToProfileSetup) {
        Navigator.of(context).pushNamedAndRemoveUntil(
          AppRoutes.profileSetup,
          (route) => false,
          arguments: user,
        );
      } else {
        Navigator.of(context)
            .pushNamedAndRemoveUntil(AppRoutes.home, (route) => false);
      }
    } on AuthException catch (e) {
      if (!mounted) return;
      setState(() => _isSubmitting = false);
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(e.message),
            backgroundColor: const Color(0xFFDC2626),
          ),
        );
    } catch (e) {
      if (!mounted) return;
      setState(() => _isSubmitting = false);
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text('Registration error: $e'),
            backgroundColor: const Color(0xFFDC2626),
          ),
        );
    }
  }

  void _navigateToLogin() {
    if (Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
    } else {
      Navigator.of(context).pushReplacementNamed(AppRoutes.login);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDesktop = isDesktopViewport(context);
    if (isDesktop) {
      return Scaffold(
        backgroundColor: const Color(0xFFF5F3FF),
        body: SafeArea(child: _buildDesktopLayout(context)),
      );
    }

    return Scaffold(
      backgroundColor: Colors.white,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 24.0, vertical: 16.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Back button
              Row(
                children: [
                  _buildBackButton(context),
                ],
              ),
              const SizedBox(height: 12),

              // Brand logo
              Center(
                child: Image.asset(
                  AppAssets.panchayatLogo,
                  height: 72,
                  fit: BoxFit.contain,
                  errorBuilder: (_, _, _) => Image.asset(
                    AppAssets.panchayatLogoOriginal,
                    height: 72,
                    fit: BoxFit.contain,
                  ),
                ),
              ),
              const SizedBox(height: 18),

              const Text(
                'Create your account',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 26,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF0F172A),
                  letterSpacing: -0.5,
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                'Join Panchayat Post and create beautiful\nposts for your community.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 14,
                  color: Color(0xFF64748B),
                  height: 1.45,
                ),
              ),
              const SizedBox(height: 24),

              if (_isLoadingSchema)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 48.0),
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (_schemaError != null || _schema == null)
                _buildSchemaErrorCard()
              else
                _buildDynamicForm(_schema!, isDesktop: false),

              const SizedBox(height: 22),
              _buildLoginFooterLink(),
              const SizedBox(height: 20),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBackButton(BuildContext context) {
    return Material(
      color: const Color(0xFFF8FAFC),
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: () {
          if (Navigator.of(context).canPop()) {
            Navigator.of(context).pop();
          } else {
            Navigator.of(context).pushReplacementNamed(AppRoutes.welcome);
          }
        },
        child: Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: const Color(0xFFE2E8F0)),
          ),
          child: const Icon(
            Icons.arrow_back_ios_new_rounded,
            size: 16,
            color: Color(0xFF0F172A),
          ),
        ),
      ),
    );
  }

  Widget _buildLoginFooterLink() {
    return Wrap(
      alignment: WrapAlignment.center,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        const Text(
          'Already have an account? ',
          style: TextStyle(fontSize: 14, color: Color(0xFF64748B)),
        ),
        GestureDetector(
          onTap: _navigateToLogin,
          child: const Text(
            'Log in',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: Color(0xFF4F46E5),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildDesktopLayout(BuildContext context) {
    return DesktopCenteredCardShell(
      splitInSingleCard: true,
      splitMaxWidth: 1080.0,
      splitLeftFlex: 4,
      splitRightFlex: 7,
      sideShowcase: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFFF5F3FF), Color(0xFFEEF2FF), Color(0xFFE0E7FF)],
          ),
        ),
        padding: const EdgeInsets.fromLTRB(28.0, 28.0, 28.0, 24.0),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Align(
              alignment: Alignment.topLeft,
              child: _buildBackButton(context),
            ),
            const SizedBox(height: 18.0),
            Column(
              children: [
                Image.asset(
                  AppAssets.panchayatLogo,
                  height: 76,
                  fit: BoxFit.contain,
                  errorBuilder: (_, _, _) => Image.asset(
                    AppAssets.panchayatLogoOriginal,
                    height: 76,
                    fit: BoxFit.contain,
                  ),
                ),
                const SizedBox(height: 16.0),
                const Text(
                  'Create Account',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 28,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF1E1B4B),
                    letterSpacing: -0.5,
                  ),
                ),
                const SizedBox(height: 8.0),
                const Text(
                  'Join Panchayat Post and create beautiful\nposts for your community.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 13.5,
                    color: Color(0xFF475569),
                    height: 1.45,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20.0),
            Image.asset(
              AppAssets.createAccountHero,
              height: 195,
              fit: BoxFit.contain,
              errorBuilder: (_, _, _) => Image.asset(
                AppAssets.loginHeroLaptop,
                height: 195,
                fit: BoxFit.contain,
              ),
            ),
          ],
        ),
      ),
      child: Container(
        color: const Color(0xFFFAF9FF),
        padding: const EdgeInsets.all(20.0),
        child: ResponsiveFormContainer(
          maxWidth: 740.0,
          outerMargin: EdgeInsets.zero,
          cardPadding: const EdgeInsets.symmetric(
            horizontal: 24.0,
            vertical: 22.0,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (_isLoadingSchema)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 64.0),
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (_schemaError != null || _schema == null)
                _buildSchemaErrorCard()
              else
                _buildDynamicForm(_schema!, isDesktop: true),
              const SizedBox(height: 16.0),
              _buildLoginFooterLink(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSchemaErrorCard() {
    return Container(
      padding: const EdgeInsets.all(20.0),
      decoration: BoxDecoration(
        color: const Color(0xFFFEF2F2),
        borderRadius: BorderRadius.circular(14.0),
        border: Border.all(color: const Color(0xFFFECACA)),
      ),
      child: Column(
        children: [
          const Icon(
            Icons.error_outline_rounded,
            size: 36,
            color: Color(0xFFDC2626),
          ),
          const SizedBox(height: 10),
          Text(
            _schemaError ?? 'Could not load registration form.',
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: Color(0xFF991B1B),
            ),
          ),
          const SizedBox(height: 14),
          ElevatedButton.icon(
            onPressed: _loadSchema,
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF0056D2),
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            icon: const Icon(Icons.refresh_rounded, size: 18),
            label: const Text('Retry'),
          ),
        ],
      ),
    );
  }

  Widget _buildDynamicForm(UserFormSchema schema, {required bool isDesktop}) {
    final selectedCat = _selectedCategoryDef;

    final leftColumnWidgets = <Widget>[
      for (final field in schema.systemFields) ...[
        _buildFieldWidget(field),
        if (field.type == 'pin' || field.key == 'pin') ...[
          const SizedBox(height: 14),
          _buildConfirmPinField(),
        ],
        const SizedBox(height: 14),
      ],
    ];

    final rightColumnWidgets = <Widget>[
      if (schema.enabled) ...[
        for (final field in schema.fields) ...[
          _buildFieldWidget(field),
          const SizedBox(height: 14),
        ],
        if (schema.categoryField != null) ...[
          _buildCategorySelector(schema.categoryField!),
          const SizedBox(height: 14),
        ],
        if (selectedCat != null)
          for (final field in selectedCat.fields) ...[
            _buildFieldWidget(field),
            const SizedBox(height: 14),
          ],
      ],
    ];

    final termsAndSubmitWidgets = <Widget>[
      // Terms & Conditions Checkbox
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 24,
            height: 24,
            child: Checkbox(
              value: _termsAccepted,
              activeColor: const Color(0xFF4F46E5),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(5),
              ),
              side: BorderSide(
                color: _showTermsError
                    ? const Color(0xFFEF4444)
                    : const Color(0xFF94A3B8),
                width: 1.5,
              ),
              onChanged: (val) {
                setState(() {
                  _termsAccepted = val ?? false;
                  if (_termsAccepted) _showTermsError = false;
                });
              },
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(top: 2.0),
              child: RichText(
                text: TextSpan(
                  style: const TextStyle(
                    fontSize: 13.0,
                    color: Color(0xFF475569),
                    height: 1.4,
                  ),
                  children: [
                    const TextSpan(text: 'I agree to the '),
                    TextSpan(
                      text: 'Terms & Conditions',
                      style: const TextStyle(
                        color: Color(0xFF4F46E5),
                        fontWeight: FontWeight.w600,
                        decoration: TextDecoration.underline,
                      ),
                      recognizer: _termsRecognizer,
                    ),
                    const TextSpan(text: ' and '),
                    TextSpan(
                      text: 'Privacy Policy',
                      style: const TextStyle(
                        color: Color(0xFF4F46E5),
                        fontWeight: FontWeight.w600,
                        decoration: TextDecoration.underline,
                      ),
                      recognizer: _privacyRecognizer,
                    ),
                    const TextSpan(text: '.'),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
      if (_showTermsError) ...[
        const SizedBox(height: 6),
        const Padding(
          padding: EdgeInsets.only(left: 34.0),
          child: Text(
            'Please agree to the Terms & Conditions and Privacy Policy.',
            style: TextStyle(
              color: Color(0xFFEF4444),
              fontSize: 12,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
      ],
      const SizedBox(height: 20),

      // Submit button
      SizedBox(
        height: 48,
        child: ElevatedButton(
          onPressed: _isSubmitting ? null : _handleRegister,
          style: ElevatedButton.styleFrom(
            backgroundColor: isDesktop
                ? const Color(0xFF5B21B6)
                : const Color(0xFF0056D2),
            foregroundColor: Colors.white,
            disabledBackgroundColor: const Color(0xFF93C5FD),
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(24),
            ),
          ),
          child: _isSubmitting
              ? const SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.5,
                    color: Colors.white,
                  ),
                )
              : const Text(
                  'Create Account →',
                  style: TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
        ),
      ),
    ];

    if (isDesktop) {
      return Form(
        key: _formKey,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: leftColumnWidgets,
              ),
            ),
            const SizedBox(width: 22.0),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ...rightColumnWidgets,
                  ...termsAndSubmitWidgets,
                ],
              ),
            ),
          ],
        ),
      );
    }

    return Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ...leftColumnWidgets,
          ...rightColumnWidgets,
          ...termsAndSubmitWidgets,
        ],
      ),
    );
  }

  Widget _buildCategorySelector(UserFormCategoryField catField) {
    final err = _fieldErrors[catField.key];

    if (catField.allowMultiple) {
      // Multi-select chips for categories/parties
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildFieldLabel(
            icon: Icons.category_rounded,
            label: catField.required ? '${catField.label} *' : catField.label,
          ),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: const Color(0xFFF8FAFC),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: err != null
                    ? const Color(0xFFDC2626)
                    : const Color(0xFFE2E8F0),
              ),
            ),
            child: Wrap(
              spacing: 8,
              runSpacing: 6,
              children: catField.options.map((opt) {
                final isSelected = _selectedCategoryKeys.contains(opt.key);
                return FilterChip(
                  label: Text(opt.label, style: const TextStyle(fontSize: 13)),
                  selected: isSelected,
                  onSelected: (val) {
                    setState(() {
                      if (val) {
                        _selectedCategoryKeys.add(opt.key);
                        _selectedCategoryKey = opt.key;
                      } else {
                        _selectedCategoryKeys.remove(opt.key);
                        _selectedCategoryKey = _selectedCategoryKeys.isNotEmpty
                            ? _selectedCategoryKeys.first
                            : null;
                      }
                    });
                  },
                  selectedColor: const Color(0xFF0056D2)
                      .withValues(alpha: 0.15),
                  checkmarkColor: const Color(0xFF0056D2),
                  labelStyle: TextStyle(
                    color: isSelected
                        ? const Color(0xFF0056D2)
                        : const Color(0xFF475569),
                    fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                  ),
                  side: BorderSide(
                    color: isSelected
                        ? const Color(0xFF0056D2)
                        : const Color(0xFFCBD5E1),
                  ),
                  backgroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(20),
                  ),
                );
              }).toList(),
            ),
          ),
          if (err != null) ...[
            const SizedBox(height: 4),
            Text(
              err,
              style: const TextStyle(color: Color(0xFFDC2626), fontSize: 12),
            ),
          ],
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildFieldLabel(
          icon: Icons.category_rounded,
          label: catField.required ? '${catField.label} *' : catField.label,
        ),
        const SizedBox(height: 8),
        DropdownButtonFormField<String>(
          initialValue: _selectedCategoryKey,
          decoration: _buildInputDecoration(
            hintText: 'Select ${catField.label}',
            prefixIcon: Icons.category_outlined,
          ).copyWith(errorText: err),
          items: catField.options
              .map(
                (opt) => DropdownMenuItem<String>(
                  value: opt.key,
                  child: Text(opt.label),
                ),
              )
              .toList(),
          onChanged: _onCategoryChanged,
          validator: (val) {
            if (catField.required && (val == null || val.isEmpty)) {
              return 'Please select ${catField.label}';
            }
            return null;
          },
        ),
      ],
    );
  }

  Widget _buildConfirmPinField() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildFieldLabel(icon: Icons.lock_rounded, label: 'Confirm PIN *'),
        const SizedBox(height: 8),
        TextFormField(
          controller: _confirmPinController,
          obscureText: _obscureConfirmPin,
          keyboardType: TextInputType.number,
          maxLength: 4,
          inputFormatters: [
            FilteringTextInputFormatter.digitsOnly,
            LengthLimitingTextInputFormatter(4),
          ],
          decoration:
              _buildInputDecoration(
                hintText: 'Re-enter your PIN',
                prefixIcon: Icons.lock_outline_rounded,
              ).copyWith(
                counterText: '',
                suffixIcon: IconButton(
                  icon: Icon(
                    _obscureConfirmPin
                        ? Icons.visibility_off_outlined
                        : Icons.visibility_outlined,
                    color: const Color(0xFF64748B),
                  ),
                  onPressed: () =>
                      setState(() => _obscureConfirmPin = !_obscureConfirmPin),
                ),
              ),
          validator: (val) {
            if (val == null || val.isEmpty) {
              return 'Please confirm your PIN';
            }
            if (val != _controllerFor('pin').text) {
              return 'PINs do not match';
            }
            return null;
          },
        ),
      ],
    );
  }

  Widget _buildFieldWidget(UserFormFieldDef field) {
    if (field.type == 'image') {
      return _buildImageField(field);
    }
    if (field.type == 'multi_select') {
      return _buildMultiSelectField(field);
    }
    if (field.type == 'select') {
      return _buildSelectField(field);
    }

    final isPin = field.type == 'pin' || field.key == 'pin';
    final isMobile = field.key == 'mobile' || field.type == 'phone';
    final controller = _controllerFor(field.key);

    TextInputType keyboardType = TextInputType.text;
    IconData prefixIcon = Icons.edit_outlined;
    int maxLines = 1;

    switch (field.type) {
      case 'textarea':
        keyboardType = TextInputType.multiline;
        prefixIcon = Icons.notes_rounded;
        maxLines = 3;
        break;
      case 'number':
        keyboardType = TextInputType.number;
        prefixIcon = Icons.numbers_rounded;
        break;
      case 'email':
        keyboardType = TextInputType.emailAddress;
        prefixIcon = Icons.email_outlined;
        break;
      case 'phone':
        keyboardType = TextInputType.phone;
        prefixIcon = Icons.phone_outlined;
        break;
      case 'link':
        keyboardType = TextInputType.url;
        prefixIcon = Icons.link_rounded;
        break;
      case 'pin':
        keyboardType = TextInputType.number;
        prefixIcon = Icons.lock_outline_rounded;
        break;
      default:
        if (field.key == 'name') prefixIcon = Icons.person_outline_rounded;
        if (isMobile) {
          keyboardType = TextInputType.phone;
          prefixIcon = Icons.phone_outlined;
        }
        break;
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildFieldLabel(
          icon: prefixIcon,
          label: field.required ? '${field.label} *' : field.label,
        ),
        const SizedBox(height: 8),
        TextFormField(
          controller: controller,
          obscureText: isPin ? _obscurePin : false,
          keyboardType: keyboardType,
          maxLines: isPin ? 1 : maxLines,
          maxLength: isPin ? 4 : null,
          inputFormatters: isPin
              ? [
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(4),
                ]
              : null,
          decoration:
              _buildInputDecoration(
                hintText: field.placeholder?.isNotEmpty == true
                    ? field.placeholder!
                    : 'Enter ${field.label}',
                prefixIcon: prefixIcon,
              ).copyWith(
                counterText: '',
                suffixIcon: isPin
                    ? IconButton(
                        icon: Icon(
                          _obscurePin
                              ? Icons.visibility_off_outlined
                              : Icons.visibility_outlined,
                          color: const Color(0xFF64748B),
                        ),
                        onPressed: () =>
                            setState(() => _obscurePin = !_obscurePin),
                      )
                    : null,
              ),
          validator: (value) {
            final raw = value ?? '';
            final trimmed = raw.trim();
            if (field.required && trimmed.isEmpty) {
              return '${field.label} is required';
            }
            if (trimmed.isEmpty) return null;

            if (isPin && (raw.isEmpty || raw.length > 4)) {
              return 'PIN must be 1 to 4 digits';
            }
            if (field.key == 'mobile' &&
                !RegExp(r'^\d{10}$').hasMatch(trimmed)) {
              return 'Enter a valid 10-digit mobile number';
            }
            if (field.type == 'email' &&
                !RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(trimmed)) {
              return 'Enter a valid email address';
            }
            if (field.type == 'number' && num.tryParse(trimmed) == null) {
              return 'Enter a valid number';
            }
            if (field.type == 'link' &&
                !(trimmed.startsWith('http://') ||
                    trimmed.startsWith('https://'))) {
              return 'Enter a valid URL starting with http:// or https://';
            }
            return null;
          },
        ),
      ],
    );
  }

  /// Renders a multi-select field as a wrap of FilterChip widgets.
  Widget _buildMultiSelectField(UserFormFieldDef field) {
    final selected = _multiSelectValues.putIfAbsent(field.key, () => {});
    final otherCtrl = _otherControllers.putIfAbsent(
      field.key,
      () => TextEditingController(),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildFieldLabel(
          icon: Icons.checklist_rounded,
          label: field.required ? '${field.label} *' : field.label,
        ),
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: const Color(0xFFF8FAFC),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0xFFE2E8F0)),
          ),
          child: Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              for (final opt in field.options)
                FilterChip(
                  label: Text(opt, style: const TextStyle(fontSize: 13)),
                  selected: selected.contains(opt),
                  onSelected: (val) {
                    setState(() {
                      if (val) {
                        selected.add(opt);
                      } else {
                        selected.remove(opt);
                      }
                    });
                  },
                  selectedColor: const Color(0xFF0056D2)
                      .withValues(alpha: 0.15),
                  checkmarkColor: const Color(0xFF0056D2),
                  labelStyle: TextStyle(
                    color: selected.contains(opt)
                        ? const Color(0xFF0056D2)
                        : const Color(0xFF475569),
                    fontWeight: selected.contains(opt)
                        ? FontWeight.w700
                        : FontWeight.w500,
                  ),
                  side: BorderSide(
                    color: selected.contains(opt)
                        ? const Color(0xFF0056D2)
                        : const Color(0xFFCBD5E1),
                  ),
                  backgroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(20),
                  ),
                ),
            ],
          ),
        ),
        if (field.allowOther) ...[
          const SizedBox(height: 8),
          TextFormField(
            controller: otherCtrl,
            decoration: _buildInputDecoration(
              hintText: 'Other (specify)',
              prefixIcon: Icons.edit_outlined,
            ),
          ),
        ],
        if (field.required && selected.isEmpty && !field.allowOther) ...[
          const SizedBox(height: 4),
          Text(
            'Please select at least one ${field.label}',
            style: const TextStyle(color: Color(0xFFDC2626), fontSize: 12),
          ),
        ],
      ],
    );
  }

  /// Renders a single-select dropdown field.
  Widget _buildSelectField(UserFormFieldDef field) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildFieldLabel(
          icon: Icons.arrow_drop_down_circle_outlined,
          label: field.required ? '${field.label} *' : field.label,
        ),
        const SizedBox(height: 8),
        DropdownButtonFormField<String>(
          initialValue: _controllerFor(field.key).text.isNotEmpty
              ? _controllerFor(field.key).text
              : null,
          decoration: _buildInputDecoration(
            hintText: field.placeholder?.isNotEmpty == true
                ? field.placeholder!
                : 'Select ${field.label}',
            prefixIcon: Icons.list_rounded,
          ),
          items: field.options
              .map(
                (opt) => DropdownMenuItem<String>(value: opt, child: Text(opt)),
              )
              .toList(),
          onChanged: (val) {
            setState(() {
              _controllerFor(field.key).text = val ?? '';
            });
          },
          validator: (val) {
            if (field.required && (val == null || val.isEmpty)) {
              return 'Please select ${field.label}';
            }
            return null;
          },
        ),
      ],
    );
  }

  Widget _buildImageField(UserFormFieldDef field) {
    final hasImage = (_imageValues[field.key] ?? '').isNotEmpty;
    final err = _fieldErrors[field.key];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildFieldLabel(
          icon: Icons.image_outlined,
          label: field.required ? '${field.label} *' : field.label,
        ),
        const SizedBox(height: 8),
        InkWell(
          onTap: () => _pickImageForField(field),
          borderRadius: BorderRadius.circular(12),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
            decoration: BoxDecoration(
              color: const Color(0xFFF8FAFC),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: err != null
                    ? const Color(0xFFDC2626)
                    : const Color(0xFFE2E8F0),
              ),
            ),
            child: Row(
              children: [
                Icon(
                  hasImage
                      ? Icons.check_circle_rounded
                      : Icons.add_photo_alternate_outlined,
                  color: hasImage
                      ? const Color(0xFF16A34A)
                      : const Color(0xFF64748B),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    hasImage
                        ? (_imageNames[field.key] ?? 'Image selected')
                        : 'Tap to upload ${field.label}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: hasImage
                          ? const Color(0xFF0F172A)
                          : const Color(0xFF64748B),
                    ),
                  ),
                ),
                if (hasImage)
                  IconButton(
                    icon: const Icon(Icons.close_rounded, size: 18),
                    onPressed: () {
                      setState(() {
                        _imageValues.remove(field.key);
                        _imageNames.remove(field.key);
                      });
                    },
                  ),
              ],
            ),
          ),
        ),
        if (err != null) ...[
          const SizedBox(height: 6),
          Text(
            err,
            style: const TextStyle(color: Color(0xFFDC2626), fontSize: 12),
          ),
        ],
      ],
    );
  }

  Widget _buildFieldLabel({required IconData icon, required String label}) {
    return Row(
      children: [
        Icon(icon, size: 16, color: const Color(0xFF475569)),
        const SizedBox(width: 6),
        Text(
          label,
          style: const TextStyle(
            fontSize: 13.5,
            fontWeight: FontWeight.w700,
            color: Color(0xFF1E293B),
          ),
        ),
      ],
    );
  }

  InputDecoration _buildInputDecoration({
    required String hintText,
    required IconData prefixIcon,
  }) {
    return InputDecoration(
      hintText: hintText,
      hintStyle: const TextStyle(color: Color(0xFF94A3B8), fontSize: 14),
      prefixIcon: Icon(prefixIcon, size: 20, color: const Color(0xFF64748B)),
      filled: true,
      fillColor: const Color(0xFFF8FAFC),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: Color(0xFF0056D2), width: 1.5),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: Color(0xFFDC2626)),
      ),
    );
  }
}
