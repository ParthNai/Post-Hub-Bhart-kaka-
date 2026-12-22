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

  String get resolvedCategoryLabel {
    final label = categoryField?.label.trim() ?? '';
    return label.isNotEmpty ? label : 'Category';
  }

  bool get allowMultipleCategories => categoryField?.allowMultiple == true;

  /// Resolves a stored category key/value to its human-readable label.
  String resolveCategoryOptionLabel(String keyOrLabel) {
    final trimmed = keyOrLabel.trim();
    if (trimmed.isEmpty) return '';
    final lower = trimmed.toLowerCase();
    for (final cat in categories) {
      if (cat.key.toLowerCase() == lower || cat.label.toLowerCase() == lower) {
        return cat.label;
      }
    }
    if (categoryField != null) {
      for (final opt in categoryField!.options) {
        if (opt.key.toLowerCase() == lower || opt.label.toLowerCase() == lower) {
          return opt.label;
        }
      }
    }
    return trimmed;
  }

  /// Collects shared [fields] followed by fields belonging to each category
  /// in [selectedCategoryKeys], deduplicated by `field.key`.
  List<UserFormFieldDef> collectFieldsForCategories(
    List<String> selectedCategoryKeys,
  ) {
    final result = <UserFormFieldDef>[];
    final seenKeys = <String>{};

    void addField(UserFormFieldDef field) {
      final k = field.key.trim();
      if (k.isEmpty || !seenKeys.add(k)) return;
      result.add(field);
    }

    for (final f in fields) {
      addField(f);
    }

    final normalizedSelected = selectedCategoryKeys
        .map((k) => k.trim().toLowerCase())
        .where((k) => k.isNotEmpty)
        .toSet();
    for (final cat in categories) {
      if (normalizedSelected.contains(cat.key.toLowerCase()) ||
          normalizedSelected.contains(cat.label.toLowerCase())) {
        for (final f in cat.fields) {
          addField(f);
        }
      }
    }
    return result;
  }

  factory UserFormSchema.fromJson(Map<String, dynamic> json) {
    final rawData = json['userForm'] is Map<String, dynamic>
        ? json['userForm'] as Map<String, dynamic>
        : (json['data'] is Map<String, dynamic>
            ? json['data'] as Map<String, dynamic>
            : json);
    final data = rawData['userForm'] is Map<String, dynamic>
        ? rawData['userForm'] as Map<String, dynamic>
        : rawData;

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

    if (categoryField == null &&
        (data['categoryLabel'] != null ||
            data['allowMultipleCategories'] != null ||
            parsedCategories.isNotEmpty)) {
      categoryField = UserFormCategoryField(
        key: 'userCategory',
        label: (data['categoryLabel'] ?? 'Category').toString().trim(),
        required: data['categoryRequired'] != false,
        options: parsedCategories
            .map((c) => UserFormOption(key: c.key, label: c.label))
            .toList(),
        allowMultiple: data['allowMultipleCategories'] == true ||
            data['allowMultiple'] == true,
      );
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
    this.options = const [],
    this.allowOther = false,
  });

  final String key;
  final String label;
  final String type;
  final bool required;
  final String? placeholder;
  /// For type == 'select' or 'multi_select': list of option strings
  final List<String> options;
  /// For multi_select: allow an "Other" free-text answer
  final bool allowOther;

  factory UserFormFieldDef.fromJson(Map<String, dynamic> json) {
    final rawOptions = json['options'];
    final parsedOptions = <String>[];
    if (rawOptions is List) {
      for (final item in rawOptions) {
        final s = item?.toString().trim() ?? '';
        if (s.isNotEmpty) parsedOptions.add(s);
      }
    }
    return UserFormFieldDef(
      key: (json['key'] ?? '').toString().trim(),
      label: (json['label'] ?? json['key'] ?? '').toString().trim(),
      type: (json['type'] ?? 'text').toString().trim().toLowerCase(),
      required: json['required'] == true,
      placeholder: json['placeholder']?.toString(),
      options: parsedOptions,
      allowOther: json['allowOther'] == true,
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
    this.allowMultiple = false,
  });

  final String key;
  final String label;
  final bool required;
  final List<UserFormOption> options;
  /// If true, users may select multiple categories/parties
  final bool allowMultiple;

  factory UserFormCategoryField.fromJson(Map<String, dynamic> json) {
    final rawOptions = json['options'];
    final parsedOptions = <UserFormOption>[];
    if (rawOptions is List) {
      for (final item in rawOptions) {
        if (item is Map<String, dynamic>) {
          parsedOptions.add(UserFormOption.fromJson(item));
        } else if (item is String) {
          parsedOptions.add(UserFormOption(key: item, label: item));
        }
      }
    }
    return UserFormCategoryField(
      key: (json['key'] ?? 'userCategory').toString().trim(),
      label: (json['label'] ?? 'Category').toString().trim(),
      required: json['required'] != false,
      options: parsedOptions,
      allowMultiple: json['allowMultiple'] == true || json['allowMultipleCategories'] == true,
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
