/// Dynamic registration form schema returned by `GET /api/app/config/user-form`.
class UserFormSchema {
  const UserFormSchema({
    required this.enabled,
    required this.systemFields,
    required this.fields,
    required this.categoryField,
    required this.categories,
  });

  final bool enabled;
  final List<UserFormFieldDef> systemFields;
  final List<UserFormFieldDef> fields;
  final UserFormCategoryField? categoryField;
  final List<UserFormCategoryDef> categories;

  factory UserFormSchema.fromJson(Map<String, dynamic> json) {
    final data = json['data'] is Map<String, dynamic>
        ? json['data'] as Map<String, dynamic>
        : json;

    final enabled = data['enabled'] == true;

    final rawSystem = data['systemFields'];
    final parsedSystem = <UserFormFieldDef>[];
    if (rawSystem is List) {
      for (final item in rawSystem) {
        if (item is Map<String, dynamic>) {
          parsedSystem.add(UserFormFieldDef.fromJson(item));
        }
      }
    }
    if (parsedSystem.isEmpty) {
      parsedSystem.addAll(const [
        UserFormFieldDef(
          key: 'name',
          label: 'Full Name',
          type: 'text',
          required: true,
        ),
        UserFormFieldDef(
          key: 'mobile',
          label: 'Mobile Number',
          type: 'phone',
          required: true,
        ),
        UserFormFieldDef(
          key: 'pin',
          label: 'PIN',
          type: 'pin',
          required: true,
        ),
      ]);
    }

    final rawFields = data['fields'];
    final parsedFields = <UserFormFieldDef>[];
    if (rawFields is List) {
      for (final item in rawFields) {
        if (item is Map<String, dynamic>) {
          parsedFields.add(UserFormFieldDef.fromJson(item));
        }
      }
    }

    UserFormCategoryField? categoryField;
    if (data['categoryField'] is Map<String, dynamic>) {
      categoryField = UserFormCategoryField.fromJson(
        data['categoryField'] as Map<String, dynamic>,
      );
    }

    final rawCategories = data['categories'];
    final parsedCategories = <UserFormCategoryDef>[];
    if (rawCategories is List) {
      for (final item in rawCategories) {
        if (item is Map<String, dynamic>) {
          parsedCategories.add(UserFormCategoryDef.fromJson(item));
        }
      }
    }

    return UserFormSchema(
      enabled: enabled,
      systemFields: parsedSystem,
      fields: parsedFields,
      categoryField: categoryField,
      categories: parsedCategories,
    );
  }
}

class UserFormFieldDef {
  const UserFormFieldDef({
    required this.key,
    required this.label,
    required this.type,
    required this.required,
    this.placeholder,
  });

  final String key;
  final String label;
  final String type;
  final bool required;
  final String? placeholder;

  factory UserFormFieldDef.fromJson(Map<String, dynamic> json) {
    return UserFormFieldDef(
      key: (json['key'] ?? '').toString().trim(),
      label: (json['label'] ?? json['key'] ?? '').toString().trim(),
      type: (json['type'] ?? 'text').toString().trim().toLowerCase(),
      required: json['required'] == true,
      placeholder: json['placeholder']?.toString(),
    );
  }
}

class UserFormOption {
  const UserFormOption({
    required this.key,
    required this.label,
  });

  final String key;
  final String label;

  factory UserFormOption.fromJson(Map<String, dynamic> json) {
    return UserFormOption(
      key: (json['key'] ?? json['value'] ?? '').toString().trim(),
      label: (json['label'] ?? json['key'] ?? '').toString().trim(),
    );
  }
}

class UserFormCategoryField {
  const UserFormCategoryField({
    required this.key,
    required this.label,
    required this.required,
    required this.options,
  });

  final String key;
  final String label;
  final bool required;
  final List<UserFormOption> options;

  factory UserFormCategoryField.fromJson(Map<String, dynamic> json) {
    final rawOptions = json['options'];
    final parsedOptions = <UserFormOption>[];
    if (rawOptions is List) {
      for (final item in rawOptions) {
        if (item is Map<String, dynamic>) {
          parsedOptions.add(UserFormOption.fromJson(item));
        }
      }
    }
    return UserFormCategoryField(
      key: (json['key'] ?? 'userCategory').toString().trim(),
      label: (json['label'] ?? 'Category').toString().trim(),
      required: json['required'] != false,
      options: parsedOptions,
    );
  }
}

class UserFormCategoryDef {
  const UserFormCategoryDef({
    required this.key,
    required this.label,
    required this.fields,
  });

  final String key;
  final String label;
  final List<UserFormFieldDef> fields;

  factory UserFormCategoryDef.fromJson(Map<String, dynamic> json) {
    final rawFields = json['fields'];
    final parsedFields = <UserFormFieldDef>[];
    if (rawFields is List) {
      for (final item in rawFields) {
        if (item is Map<String, dynamic>) {
          parsedFields.add(UserFormFieldDef.fromJson(item));
        }
      }
    }
    return UserFormCategoryDef(
      key: (json['key'] ?? '').toString().trim(),
      label: (json['label'] ?? json['key'] ?? '').toString().trim(),
      fields: parsedFields,
    );
  }
}
