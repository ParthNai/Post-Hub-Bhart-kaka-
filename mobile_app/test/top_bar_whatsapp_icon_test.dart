import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:panchayat_post/core/localization/locale_controller.dart';
import 'package:panchayat_post/core/services/session_service.dart';
import 'package:panchayat_post/core/widgets/whatsapp_icon.dart';
import 'package:panchayat_post/features/auth/data/auth_service.dart';
import 'package:panchayat_post/features/auth/domain/models/user_profile.dart';
import 'package:panchayat_post/features/festivals/data/services/festival_service.dart';
import 'package:panchayat_post/features/festivals/domain/models/festival_item.dart';
import 'package:panchayat_post/features/festivals/presentation/screens/festivals_screen.dart';
import 'package:panchayat_post/features/home/data/home_content_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeAuthService extends AuthService {
  _FakeAuthService(this._user);

  final UserProfile? _user;

  @override
  Future<UserProfile?> getCurrentUser({bool refreshRemote = true}) async =>
      _user;
}

class _EmptyFestivalService extends FestivalService {
  @override
  Future<List<FestivalItem>> fetchAdminFestivals() async => const [];
}

HomeContentService _buildEmptyHomeContentService() {
  final client = MockClient(
    (_) async => http.Response(
      jsonEncode({
        'status': 200,
        'data': {
          'showHomeGreetingsFirst': false,
          'greetings': [],
          'upComingFestivals': [],
          'subCategories': [],
        },
      }),
      200,
    ),
  );
  return HomeContentService(
    sessionService: SessionService(),
    httpClient: client,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('Top Bar WhatsApp Icon & Spacing', () {
    testWidgets('WhatsAppIcon paints vector glyph at requested size', (
      tester,
    ) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Center(
              child: WhatsAppIcon(size: 36.0),
            ),
          ),
        ),
      );

      final iconFinder = find.byType(WhatsAppIcon);
      expect(iconFinder, findsOneWidget);
      final size = tester.getSize(iconFinder);
      expect(size, const Size(36.0, 36.0));
      expect(
        find.descendant(of: iconFinder, matching: find.byType(CustomPaint)),
        findsOneWidget,
      );
    });

    testWidgets(
      'FestivalsScreen top bar uses real WhatsAppIcon with generous spacing from ID pill and no overflow',
      (tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final fakeUser = UserProfile(
          userId: 'u_1',
          fullName: 'Test User',
          username: '9876543210',
          passwordHash: 'hash',
          createdAt: DateTime(2026, 1, 1),
          acceptedLegalTimestamp: DateTime(2026, 1, 1),
          uniqueId: 'PP1042',
        );

        await tester.pumpWidget(
          LocaleScope(
            controller: LocaleController(initialLanguage: 'en'),
            child: MaterialApp(
              home: FestivalsScreen(
                authService: _FakeAuthService(fakeUser),
                festivalService: _EmptyFestivalService(),
                homeContentService: _buildEmptyHomeContentService(),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final waButton = find.byKey(const ValueKey('header_whatsapp_support_btn'));
        final idPill = find.byKey(const ValueKey('header_unique_id_pill'));

        expect(waButton, findsOneWidget);
        expect(idPill, findsOneWidget);
        expect(
          find.descendant(of: waButton, matching: find.byType(WhatsAppIcon)),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('festivals_top_header')),
            matching: find.byIcon(Icons.chat_rounded),
          ),
          findsNothing,
        );

        final pillRect = tester.getRect(idPill);
        final waRect = tester.getRect(waButton);
        expect(waRect.left - pillRect.right, greaterThanOrEqualTo(12.0));
        expect(waRect.right, lessThanOrEqualTo(360.0 - 16.0));
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'FestivalsScreen top bar handles narrow 320px width and long unique ID without overflow',
      (tester) async {
        tester.view.physicalSize = const Size(320, 720);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final fakeUser = UserProfile(
          userId: 'u_2',
          fullName: 'Long ID User',
          username: '9876543211',
          passwordHash: 'hash',
          createdAt: DateTime(2026, 1, 1),
          acceptedLegalTimestamp: DateTime(2026, 1, 1),
          uniqueId: 'VERYLONGID123456',
        );

        await tester.pumpWidget(
          LocaleScope(
            controller: LocaleController(initialLanguage: 'en'),
            child: MaterialApp(
              home: FestivalsScreen(
                authService: _FakeAuthService(fakeUser),
                festivalService: _EmptyFestivalService(),
                homeContentService: _buildEmptyHomeContentService(),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final waButton = find.byKey(const ValueKey('header_whatsapp_support_btn'));
        final idPill = find.byKey(const ValueKey('header_unique_id_pill'));
        expect(waButton, findsOneWidget);
        expect(idPill, findsOneWidget);

        final pillRect = tester.getRect(idPill);
        final waRect = tester.getRect(waButton);
        expect(waRect.left - pillRect.right, greaterThanOrEqualTo(12.0));
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'FestivalsScreen top bar renders cleanly without unique ID',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(
          LocaleScope(
            controller: LocaleController(initialLanguage: 'en'),
            child: MaterialApp(
              home: FestivalsScreen(
                authService: _FakeAuthService(null),
                festivalService: _EmptyFestivalService(),
                homeContentService: _buildEmptyHomeContentService(),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final waButton = find.byKey(const ValueKey('header_whatsapp_support_btn'));
        final titleFinder = find.text('Festivals').first;

        expect(waButton, findsOneWidget);
        expect(find.byKey(const ValueKey('header_unique_id_pill')), findsNothing);
        expect(
          find.descendant(of: waButton, matching: find.byType(WhatsAppIcon)),
          findsOneWidget,
        );

        final titleRect = tester.getRect(titleFinder);
        final waRect = tester.getRect(waButton);
        expect(waRect.left - titleRect.right, greaterThanOrEqualTo(10.0));
        expect(tester.takeException(), isNull);
      },
    );
  });
}
