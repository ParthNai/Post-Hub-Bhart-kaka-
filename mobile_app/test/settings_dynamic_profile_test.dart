import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:panchayat_post/core/localization/locale_controller.dart';
import 'package:panchayat_post/core/services/app_config_service.dart';
import 'package:panchayat_post/core/services/session_service.dart';
import 'package:panchayat_post/features/auth/data/auth_service.dart';
import 'package:panchayat_post/features/profile/presentation/screens/profile_screen.dart';
import 'package:panchayat_post/features/profile/presentation/screens/settings_screen.dart';
import 'package:panchayat_post/features/profile/presentation/widgets/dynamic_user_profile_section.dart';
import 'package:shared_preferences/shared_preferences.dart';

final Uint8List _kSamplePngBytes = Uint8List.fromList(<int>[
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D,
  0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89, 0x00, 0x00, 0x00,
  0x0A, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
  0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00, 0x00, 0x00, 0x00, 0x49,
  0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
]);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    AppConfigService.instance.setServerBaseUrl('https://api.test.local');
  });

  testWidgets(
    'SettingsScreen fetches /api/details + /api/app/config/user-form, renders all dynamic fields + extra keys, edits and syncs via updateprofile + details refresh',
    (tester) async {
      final prefs = await SharedPreferences.getInstance();
      final session = SessionService(preferences: prefs);
      await session.saveSession(userId: 'u_99', token: 'jwt_test_token');

      var currentServerName = 'Suresh Chaudhary';
      var currentUserCategory = 'sarpanch';
      var currentUserCategories = <String>['sarpanch'];
      var currentCustomDetails = <String, dynamic>{
        'designation': 'Sarpanch',
        'taluka': 'Anand',
        'committee_roles': ['Water Board', 'Roads'],
        'party_logo': '/uploaded/party_logo.png',
        'empty_shared': '',
        'legacy_gram_code': 'GP-889',
      };
      var detailsFetchCount = 0;
      Map<String, dynamic>? capturedUpdatePayload;

      final mockClient = MockClient((request) async {
        final path = request.url.path;
        if (request.method == 'GET' && path == '/api/details') {
          detailsFetchCount++;
          return http.Response(
            jsonEncode({
              'user': {
                '_id': 'u_99',
                'uniqueId': '099',
                'name': currentServerName,
                'mobile': '9876543210',
                'profileImage': '/uploaded/avatar_99.png',
                'userCategory': currentUserCategory,
                'userCategories': currentUserCategories,
                'customDetails': currentCustomDetails,
              },
            }),
            200,
            headers: const {'content-type': 'application/json'},
          );
        }

        if (request.method == 'GET' && path == '/api/app/config/user-form') {
          return http.Response(
            jsonEncode({
              'userForm': {
                'enabled': true,
                'categoryLabel': 'Political Party / Role',
                'allowMultipleCategories': true,
                'fields': [
                  {
                    'key': 'designation',
                    'label': 'Designation',
                    'type': 'text',
                    'required': true,
                  },
                  {
                    'key': 'empty_shared',
                    'label': 'Office Motto',
                    'type': 'text',
                    'required': false,
                  },
                ],
                'categories': [
                  {
                    'key': 'sarpanch',
                    'label': 'Gram Sarpanch',
                    'fields': [
                      {
                        'key': 'designation', // duplicate key -> should deduplicate
                        'label': 'Duplicate Designation',
                        'type': 'text',
                        'required': false,
                      },
                      {
                        'key': 'taluka',
                        'label': 'Taluka Block',
                        'type': 'text',
                        'required': true,
                      },
                      {
                        'key': 'committee_roles',
                        'label': 'Committee Roles',
                        'type': 'multi_select',
                        'required': false,
                        'options': ['Water Board', 'Roads', 'Education'],
                      },
                      {
                        'key': 'party_logo',
                        'label': 'Party Emblem',
                        'type': 'image',
                        'required': false,
                      },
                    ],
                  },
                  {
                    'key': 'youth_wing',
                    'label': 'Youth Leader',
                    'fields': [
                      {
                        'key': 'ward_no',
                        'label': 'Ward Number',
                        'type': 'number',
                        'required': false,
                      },
                    ],
                  },
                ],
              },
            }),
            200,
            headers: const {'content-type': 'application/json'},
          );
        }

        if (request.method == 'POST' && path == '/api/user/updateprofile') {
          capturedUpdatePayload =
              jsonDecode(request.body) as Map<String, dynamic>;
          currentServerName =
              capturedUpdatePayload!['name']?.toString() ?? currentServerName;
          currentUserCategory =
              capturedUpdatePayload!['userCategory']?.toString() ??
              currentUserCategory;
          if (capturedUpdatePayload!['userCategories'] is List) {
            currentUserCategories =
                (capturedUpdatePayload!['userCategories'] as List)
                    .map((e) => e.toString())
                    .toList();
          }
          if (capturedUpdatePayload!['customDetails'] is Map) {
            currentCustomDetails = Map<String, dynamic>.from(
              capturedUpdatePayload!['customDetails'] as Map,
            );
          }
          return http.Response(
            jsonEncode({
              'status': true,
              'user': {
                '_id': 'u_99',
                'uniqueId': '099',
                'name': currentServerName,
                'mobile': '9876543210',
                'profileImage': '/uploaded/avatar_99_new.png',
                'userCategory': currentUserCategory,
                'userCategories': currentUserCategories,
                'customDetails': currentCustomDetails,
              },
            }),
            200,
            headers: const {'content-type': 'application/json'},
          );
        }

        return http.Response('{}', 200);
      });

      final authService = AuthService(
        preferences: prefs,
        sessionService: session,
        httpClient: mockClient,
      );

      await tester.pumpWidget(
        LocaleScope(
          controller: LocaleController(initialLanguage: 'en'),
          child: MaterialApp(
            home: MediaQuery(
              data: const MediaQueryData(size: Size(420, 1400)),
              child: SettingsScreen(
                authService: authService,
                pickProfileImage: (_) async => (
                  bytes: _kSamplePngBytes,
                  fileName: 'new_avatar.png',
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Core details shown at top
      expect(find.byKey(const ValueKey('settings_user_name')), findsOneWidget);
      expect(find.text('Suresh Chaudhary'), findsOneWidget);
      expect(find.text('+91 9876543210'), findsOneWidget);
      expect(find.text('#099'), findsOneWidget);

      // Category label & mapped option label (NOT raw key)
      expect(find.text('Political Party / Role'), findsOneWidget);
      expect(find.text('Gram Sarpanch'), findsOneWidget);

      // Shared + Category fields (deduplicated by key: Duplicate Designation absent!)
      expect(find.text('Designation'), findsOneWidget);
      expect(find.text('Sarpanch'), findsOneWidget);
      expect(find.text('Duplicate Designation'), findsNothing);
      expect(find.text('Taluka Block'), findsOneWidget);
      expect(find.text('Anand'), findsOneWidget);
      expect(find.text('Committee Roles'), findsOneWidget);
      expect(find.text('Water Board'), findsOneWidget);
      expect(find.text('Roads'), findsOneWidget);
      expect(find.text('Party Emblem'), findsOneWidget);
      expect(find.byKey(const ValueKey('detail_img_party_logo')), findsOneWidget);

      // Verify relative image URL /uploaded/party_logo.png was resolved to full URL
      final emblemWidget = tester.widget<DynamicMediaImage>(
        find.byKey(const ValueKey('detail_img_party_logo')),
      );
      expect(
        AppConfigService.instance.resolveMediaUrl(emblemWidget.source),
        'https://api.test.local/uploaded/party_logo.png',
      );

      // Empty configured field displays Not provided
      expect(find.text('Office Motto'), findsOneWidget);
      expect(find.text('Not provided'), findsOneWidget);

      // Extra non-empty customDetails key is preserved and displayed
      expect(find.text('Legacy Gram Code'), findsOneWidget);
      expect(find.text('GP-889'), findsOneWidget);

      final detailsBeforeEdit = detailsFetchCount;

      // Open Edit sheet
      await tester.tap(find.byKey(const ValueKey('settings_details_edit_btn')));
      await tester.pumpAndSettle();

      // Edit full name + taluka + add Education chip + change photo
      await tester.enterText(
        find.byKey(const ValueKey('edit_sheet_name_input')),
        'Sureshbhai Chaudhary',
      );
      await tester.enterText(
        find.byKey(const ValueKey('edit_field_input_taluka')),
        'Kheda',
      );
      await tester.ensureVisible(find.text('Education'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Education'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(
        find.byKey(const ValueKey('edit_sheet_change_photo_btn')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('edit_sheet_change_photo_btn')));
      await tester.pumpAndSettle();

      // Interactive Zoom/Crop Photo Adjust Dialog appears!
      expect(find.byKey(const ValueKey('photo_adjust_dialog')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('photo_adjust_zoom_in_btn')));
      await tester.pumpAndSettle();
      expect(find.text('1.3x'), findsOneWidget); // 1.25x rounded to 1.3x
      await tester.tap(find.byKey(const ValueKey('photo_adjust_save_btn')));
      await tester.pumpAndSettle();

      // Submit updateprofile
      await tester.ensureVisible(
        find.byKey(const ValueKey('edit_sheet_save_btn')),
      );
      await tester.tap(find.byKey(const ValueKey('edit_sheet_save_btn')));
      await tester.pumpAndSettle();

      expect(capturedUpdatePayload, isNotNull);
      expect(capturedUpdatePayload!['name'], 'Sureshbhai Chaudhary');
      expect(capturedUpdatePayload!['userCategories'], ['sarpanch']);
      expect(
        (capturedUpdatePayload!['customDetails'] as Map)['taluka'],
        'Kheda',
      );
      expect(
        (capturedUpdatePayload!['customDetails'] as Map)['committee_roles'],
        containsAll(['Water Board', 'Roads', 'Education']),
      );
      expect(
        capturedUpdatePayload!['profileImage'].toString(),
        startsWith('data:image/png;base64,'),
      );

      // GET /api/details was refreshed after updateprofile
      expect(detailsFetchCount, greaterThan(detailsBeforeEdit));
      expect(find.text('Sureshbhai Chaudhary'), findsOneWidget);
      expect(find.text('Kheda'), findsOneWidget);
      expect(find.text('Education'), findsOneWidget);

      // Test direct avatar photo change in Settings with Rotate + Reset + Zoom Slider
      capturedUpdatePayload = null;
      await tester.tap(find.byKey(const ValueKey('settings_change_photo_btn')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('photo_adjust_dialog')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('photo_adjust_zoom_in_btn')));
      await tester.tap(find.byKey(const ValueKey('photo_adjust_rotate_btn')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('photo_adjust_reset_btn')));
      await tester.pumpAndSettle();
      expect(find.text('1.0x'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('photo_adjust_zoom_in_btn')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('photo_adjust_save_btn')));
      await tester.pumpAndSettle();
      expect(
        capturedUpdatePayload?['profileImage']?.toString(),
        startsWith('data:image/png;base64,'),
      );

      // Verify ProfileScreen also displays the dynamic config cleanly
      await tester.pumpWidget(
        LocaleScope(
          controller: LocaleController(initialLanguage: 'en'),
          child: MaterialApp(
            home: MediaQuery(
              data: const MediaQueryData(size: Size(420, 1400)),
              child: ProfileScreen(authService: authService),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Political Party / Role'), findsOneWidget);
      expect(find.text('Kheda'), findsOneWidget);
    },
  );
}
