import 'dart:async';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:panchayat_post/core/constants/app_assets.dart';
import 'package:panchayat_post/core/routes/app_routes.dart';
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
      ..onTap =
          () => LegalDialogHelper.showPolicyDialog(context, isPrivacy: false);
    _privacyRecognizer = TapGestureRecognizer()
      ..onTap =
          () => LegalDialogHelper.showPolicyDialog(context, isPrivacy: true);

    _loadSchema();
  }

  @override
  void dispose() {
    for (final c in _controllers.values) {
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
      final uploadedStr = await _authService.saveProfilePhoto(
        userId: 'register_temp',
        imageBytes: bytes,
        fileName: picked.name,
      );
      if (!mounted) return;
      setState(() {
        _imageValues[field.key] = uploadedStr;
        _imageNames[field.key] = picked.name;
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
        userCategory: schema.enabled ? _selectedCategoryKey : null,
        customDetails:
            schema.enabled && customDetails.isNotEmpty ? customDetails : null,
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
        Navigator.of(context).pushNamedAndRemoveUntil(
          AppRoutes.home,
          (route) => false,
        );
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
                  Material(
                    color: const Color(0xFFF8FAFC),
                    shape: const CircleBorder(),
                    child: InkWell(
                      customBorder: const CircleBorder(),
                      onTap: () {
                        if (Navigator.of(context).canPop()) {
                          Navigator.of(context).pop();
                        } else {
                          Navigator.of(context)
                              .pushReplacementNamed(AppRoutes.welcome);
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
                  ),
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
                _buildDynamicForm(_schema!),

              const SizedBox(height: 22),

              // Login Link
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Text(
                    'Already have an account? ',
                    style: TextStyle(
                      fontSize: 14,
                      color: Color(0xFF64748B),
                    ),
                  ),
                  GestureDetector(
                    onTap: _navigateToLogin,
                    child: const Text(
                      'Log in',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF0056D2),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 20),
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

  Widget _buildDynamicForm(UserFormSchema schema) {
    final selectedCat = _selectedCategoryDef;

    return Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 1. System fields from API schema (name, mobile, pin)
          for (final field in schema.systemFields) ...[
            _buildFieldWidget(field),
            if (field.type == 'pin' || field.key == 'pin') ...[
              const SizedBox(height: 16),
              _buildConfirmPinField(),
            ],
            const SizedBox(height: 16),
          ],

          // 2. Admin-configured shared fields & category selector (only when enabled == true)
          if (schema.enabled) ...[
            for (final field in schema.fields) ...[
              _buildFieldWidget(field),
              const SizedBox(height: 16),
            ],
            if (schema.categoryField != null) ...[
              _buildCategorySelector(schema.categoryField!),
              const SizedBox(height: 16),
            ],
            if (selectedCat != null)
              for (final field in selectedCat.fields) ...[
                _buildFieldWidget(field),
                const SizedBox(height: 16),
              ],
          ],

          // 3. Terms & Conditions Checkbox
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 24,
                height: 24,
                child: Checkbox(
                  value: _termsAccepted,
                  activeColor: const Color(0xFF0056D2),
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
                        fontSize: 13.5,
                        color: Color(0xFF475569),
                        height: 1.4,
                      ),
                      children: [
                        const TextSpan(text: 'I agree to the '),
                        TextSpan(
                          text: 'Terms & Conditions',
                          style: const TextStyle(
                            color: Color(0xFF0056D2),
                            fontWeight: FontWeight.w600,
                            decoration: TextDecoration.underline,
                          ),
                          recognizer: _termsRecognizer,
                        ),
                        const TextSpan(text: ' and '),
                        TextSpan(
                          text: 'Privacy Policy',
                          style: const TextStyle(
                            color: Color(0xFF0056D2),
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
          const SizedBox(height: 24),

          // Submit button
          SizedBox(
            height: 52,
            child: ElevatedButton(
              onPressed: _isSubmitting ? null : _handleRegister,
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF0056D2),
                foregroundColor: Colors.white,
                disabledBackgroundColor: const Color(0xFF93C5FD),
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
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
        ],
      ),
    );
  }

  Widget _buildCategorySelector(UserFormCategoryField catField) {
    final err = _fieldErrors[catField.key];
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
          maxLength: 100,
          decoration: _buildInputDecoration(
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
        keyboardType = TextInputType.visiblePassword;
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
          maxLength: isPin ? 100 : null,
          decoration: _buildInputDecoration(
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

            if (isPin && (raw.isEmpty || raw.length > 100)) {
              return 'PIN must be 1 to 100 characters';
            }
            if (field.key == 'mobile' && !RegExp(r'^\d{10}$').hasMatch(trimmed)) {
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
