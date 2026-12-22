import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:panchayat_post/core/services/app_config_service.dart';
import 'package:panchayat_post/core/services/app_init_service.dart';
import 'package:panchayat_post/core/services/session_service.dart';
import 'package:panchayat_post/features/auth/data/auth_service.dart';
import 'package:panchayat_post/features/auth/domain/models/user_profile.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AuthService authService;
  late SessionService sessionService;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    sessionService = SessionService(preferences: prefs);
    authService = AuthService(
      preferences: prefs,
      sessionService: sessionService,
    );
  });

  group('AuthService Unit Tests', () {
    test('primary profile photo prefers the registered frame cutout', () {
      expect(
        UserProfile.resolvePrimaryPhotoUrl(
          {'profileImage': 'https://example.test/old-profile.jpg'},
          frameData: {'userPhoto': '/uploaded/image/userPhotos/cutout.png'},
        ),
        '/uploaded/image/userPhotos/cutout.png',
      );
    });

    test('primary photo skips placeholder avatars and falls back to user photo fields', () {
      expect(
        UserProfile.resolvePrimaryPhotoUrl(
          {'profileImage': 'https://ui-avatars.com/api/?name=User'},
          customDetails: {
            'left_side_photo': '/uploaded/image/userPhotos/left.png',
          },
        ),
        '/uploaded/image/userPhotos/left.png',
      );
      expect(
        UserProfile.resolvePrimaryPhotoUrl({
          'profileImage': 'https://ui-avatars.com/api/?name=User',
        }),
        isNull,
      );
    });

    test('Password hashing produces consistent SHA-256 salted hash and never stores plaintext', () {
      final hash1 = AuthService.hashPassword('MySecurePass1');
      final hash2 = AuthService.hashPassword('MySecurePass1');
      final hash3 = AuthService.hashPassword('DifferentPass1');

      expect(hash1, equals(hash2));
      expect(hash1, isNot(equals('MySecurePass1')));
      expect(hash1, isNot(equals(hash3)));
      expect(hash1.length, equals(64)); // Standard SHA-256 hex string length
    });

    test('Password policy validator accurately validates criteria', () {
      // Min length (8)
      expect(AuthService.validatePasswordMinLength('Abc1234'), isFalse);
      expect(AuthService.validatePasswordMinLength('Abc12345'), isTrue);

      // Upper and lower case
      expect(AuthService.validatePasswordCases('lowercase123'), isFalse);
      expect(AuthService.validatePasswordCases('UPPERCASE123'), isFalse);
      expect(AuthService.validatePasswordCases('UpperLower123'), isTrue);

      // Number
      expect(AuthService.validatePasswordNumber('NoNumberPass'), isFalse);
      expect(AuthService.validatePasswordNumber('WithNumber1'), isTrue);

      // All criteria combined (requires at least 8 characters)
      expect(AuthService.isPasswordValid('weak'), isFalse);
      expect(AuthService.isPasswordValid('validPass1'), isTrue);
      expect(AuthService.isPasswordValid('1111111111'), isTrue);
    });

    test('Username format validator restricts to alphanumeric and underscores (3-30 chars)', () {
      expect(AuthService.isUsernameFormatValid('ab'), isFalse); // Too short
      expect(AuthService.isUsernameFormatValid('abc'), isTrue);
      expect(AuthService.isUsernameFormatValid('user_123'), isTrue);
      expect(
        AuthService.isUsernameFormatValid('user@name'),
        isFalse,
      ); // Special characters not allowed
      expect(
        AuthService.isUsernameFormatValid('user name'),
        isFalse,
      ); // Spaces not allowed
      expect(AuthService.isUsernameFormatValid('a' * 31), isFalse); // Too long
    });

    test('Username availability check returns true for new and false for registered', () async {
      final isAvailableBefore = await authService.checkUsernameAvailability(
        'sarpanch_raj',
      );
      expect(isAvailableBefore, isTrue);

      await authService.registerUser(
        fullName: 'Rajesh Patel',
        username: 'sarpanch_raj',
        password: 'Password123',
      );

      final isAvailableAfter = await authService.checkUsernameAvailability(
        'sarpanch_raj',
      );
      expect(isAvailableAfter, isFalse);

      // Case insensitive check
      final isAvailableUpper = await authService.checkUsernameAvailability(
        'SARPANCH_RAJ',
      );
      expect(isAvailableUpper, isFalse);
    });

    test('Successful registration persists profile, hashes password, and creates active session', () async {
      final profile = await authService.registerUser(
        fullName: 'Rameshbhai Prajapati',
        username: 'ramesh_gram',
        password: 'SecureVillage123',
      );

      expect(profile.fullName, equals('Rameshbhai Prajapati'));
      expect(profile.username, equals('ramesh_gram'));
      expect(profile.passwordHash, isNot(equals('SecureVillage123')));
      expect(profile.status, equals('active'));
      expect(profile.acceptedLegalVersion, equals('1.0'));

      // Check session status in SessionService
      final sessionState = await sessionService.checkSession();
      expect(sessionState, equals(SessionState.authenticated));
    });

    test('Duplicate username registration throws AuthException', () async {
      await authService.registerUser(
        fullName: 'First User',
        username: 'village_post',
        password: 'Password123',
      );

      expect(
        () => authService.registerUser(
          fullName: 'Second User',
          username: 'village_post',
          password: 'Password456',
        ),
        throwsA(isA<AuthException>()),
      );
    });

    test(
      'HTTP 413 explains that registration images should be smaller',
      () async {
        final client = MockClient(
          (_) async => http.Response('Payload Too Large', 413),
        );
        final remoteAuth = AuthService(
          sessionService: sessionService,
          httpClient: client,
        );

        await expectLater(
          remoteAuth.registerUser(
            fullName: 'Test User',
            username: 'test_user_413',
            password: '1234',
          ),
          throwsA(
            isA<AuthException>().having(
              (error) => error.message,
              'message',
              contains('Choose smaller images'),
            ),
          ),
        );
      },
    );

    test('Login authenticates with valid credentials and rejects incorrect password', () async {
      await authService.registerUser(
        fullName: 'User Test',
        username: 'test_user',
        password: 'Password123',
      );

      // Successful login
      final profile = await authService.login(
        username: 'test_user',
        password: 'Password123',
      );
      expect(profile.username, equals('test_user'));

      // Incorrect password
      expect(
        () =>
            authService.login(username: 'test_user', password: 'WrongPassword'),
        throwsA(isA<AuthException>()),
      );

      // Non-existent user
      expect(
        () =>
            authService.login(username: 'ghost_user', password: 'Password123'),
        throwsA(isA<AuthException>()),
      );
    });

    test('getCurrentUser refreshes /api/details and rewrites stale loopback URLs in frameData and customDetails', () async {
      final prefs = await SharedPreferences.getInstance();
      final sess = SessionService(preferences: prefs);
      await sess.saveSession(token: 'jwt-details-token', userId: 'u-remote-1');

      final expectedBase = AppConfigService.instance.serverBaseUrl.replaceAll(
        RegExp(r'/+$'),
        '',
      );

      final client = MockClient((request) async {
        if (request.url.path == '/api/details') {
          expect(request.headers['Authorization'], isNotNull);
          return http.Response(
            jsonEncode({
              'user': {
                '_id': 'u-remote-1',
                'name': 'Kiranbhai Patel',
                'mobile': '9876543210',
                'profileImage': 'http://127.0.0.1:4000/uploaded/image/userPhotos/cutout_main.png',
                'frameData': {
                  'userPhoto': 'http://localhost:4000/uploaded/image/userPhotos/cutout_frame.png',
                  'suvichar_photo': 'http://127.0.0.1:4000/uploaded/image/userPhotos/cat_suvichar.png',
                  'designation': 'Sarpanch',
                  'taluka': 'Visnagar',
                  'district': 'Mehsana',
                  'village': 'Kansa',
                },
                'customDetails': {
                  'photo': 'http://127.0.0.1:4000/uploaded/image/userPhotos/custom_photo.png',
                  'tagline': 'Seva Parmo Dharma',
                },
                'personalFrames': [
                  {
                    '_id': 'pf-1',
                    'path': 'http://localhost:4000/uploaded/image/frames/personal_1.png',
                    'frameName': 'My Cutout Frame',
                  },
                ],
              },
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        return http.Response('{}', 404);
      });

      final remoteAuth = AuthService(
        preferences: prefs,
        sessionService: sess,
        httpClient: client,
      );

      final profile = await remoteAuth.getCurrentUser(refreshRemote: true);
      expect(profile, isNotNull);
      expect(
        profile!.profilePhotoUrl,
        '$expectedBase/uploaded/image/userPhotos/cutout_frame.png',
      );
      expect(
        profile.frameData?['suvichar_photo'],
        '$expectedBase/uploaded/image/userPhotos/cat_suvichar.png',
      );
      expect(
        profile.customDetails?['photo'],
        '$expectedBase/uploaded/image/userPhotos/custom_photo.png',
      );
      expect(
        profile.personalFrames.first['path'],
        '$expectedBase/uploaded/image/frames/personal_1.png',
      );
      expect(profile.postTitle, 'Sarpanch');
      expect(profile.taluka, 'Visnagar');
      expect(profile.district, 'Mehsana');
      expect(profile.effectiveVillage, 'Kansa');

      // Priority order check: frameData[variableName] -> frameData['userPhoto'] -> profileImage -> customDetails
      expect(
        profile.resolveRegionImageUrl('suvichar_photo'),
        '$expectedBase/uploaded/image/userPhotos/cat_suvichar.png',
      );
      expect(
        profile.resolveRegionImageUrl('userPhoto'),
        '$expectedBase/uploaded/image/userPhotos/cutout_frame.png',
      );
      expect(
        profile.resolveRegionImageUrl('customDetails.photo'),
        '$expectedBase/uploaded/image/userPhotos/cutout_frame.png',
      );
    });

    test(
      'server cutout URL always beats raw local gallery file path and data URI',
      () {
        const cutoutUrl =
            'https://cdn.example.test/uploaded/image/userPhotos/cutout_abc.png';
        final user = UserProfile(
          userId: 'u-cutout',
          fullName: 'Leader',
          username: '9999999999',
          passwordHash: '',
          profilePhotoUrl:
              '/data/user/0/com.panchayatpost/cache/raw_gallery.jpg',
          frameData: const {
            'userPhoto': cutoutUrl,
            'left_side_photo': 'file:///storage/emulated/0/DCIM/raw.jpg',
          },
          customDetails: const {
            'photo': 'data:image/jpeg;base64,/9j/4AAQSkZJRgABAQ==',
            'left_side_photo': '/storage/emulated/0/Pictures/raw.jpg',
          },
          createdAt: DateTime(2025),
          acceptedLegalTimestamp: DateTime(2025),
        );

        expect(user.resolveRegionImageUrl('left_side_photo'), cutoutUrl);
        expect(user.resolveRegionImageUrl('customDetails.photo'), cutoutUrl);
        expect(user.resolveRegionImageUrl('userPhoto'), cutoutUrl);
        expect(user.effectiveProfilePhotoUrl, cutoutUrl);
      },
    );

    test('registerUser strips temporary raw photo and stores server cutout from /api/details', () async {
      final prefs = await SharedPreferences.getInstance();
      final sess = SessionService(preferences: prefs);
      final expectedBase = AppConfigService.instance.serverBaseUrl.replaceAll(
        RegExp(r'/+$'),
        '',
      );
      var detailsCalled = false;

      final client = MockClient((request) async {
        if (request.url.path == '/api/register') {
          return http.Response(
            jsonEncode({
              'status': true,
              'token': 'reg-jwt-token',
              'user': {
                '_id': 'u-reg-1',
                'name': 'Harish Patel',
                'mobile': '9898989898',
                'profileImage': 'uploaded/image/userPhotos/cutout_reg.png',
              },
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        if (request.url.path == '/api/details') {
          detailsCalled = true;
          return http.Response(
            jsonEncode({
              'user': {
                '_id': 'u-reg-1',
                'name': 'Harish Patel',
                'mobile': '9898989898',
                'profileImage': '/uploaded/image/userPhotos/cutout_reg.png',
                'frameData': {
                  'userPhoto': '/uploaded/image/userPhotos/cutout_reg.png',
                },
              },
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        return http.Response('{}', 404);
      });

      final remoteAuth = AuthService(
        preferences: prefs,
        sessionService: sess,
        httpClient: client,
      );

      final profile = await remoteAuth.registerUser(
        fullName: 'Harish Patel',
        username: '9898989898',
        password: 'Password123',
        customDetails: const {
          'left_side_photo': 'data:image/jpeg;base64,/9j/4AAQSkZJRgABAQ==',
        },
      );

      expect(detailsCalled, isTrue);
      expect(
        profile.profilePhotoUrl,
        '$expectedBase/uploaded/image/userPhotos/cutout_reg.png',
      );
      expect(
        profile.customDetails?['left_side_photo'],
        '$expectedBase/uploaded/image/userPhotos/cutout_reg.png',
      );
    });

    test('AppInitService refreshes /api/details on startup when user has a valid session token', () async {
      final prefs = await SharedPreferences.getInstance();
      final sess = SessionService(preferences: prefs);
      await sess.saveSession(token: 'startup-jwt-token', userId: 'u-start-1');
      final expectedBase = AppConfigService.instance.serverBaseUrl.replaceAll(
        RegExp(r'/+$'),
        '',
      );
      var detailsCalled = false;

      final client = MockClient((request) async {
        if (request.url.path == '/api/details') {
          detailsCalled = true;
          return http.Response(
            jsonEncode({
              'user': {
                '_id': 'u-start-1',
                'name': 'Startup User',
                'mobile': '9123456789',
                'frameData': {
                  'userPhoto': '/uploaded/image/userPhotos/cutout_startup.png',
                },
              },
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        return http.Response('{}', 404);
      });

      final remoteAuth = AuthService(
        preferences: prefs,
        sessionService: sess,
        httpClient: client,
      );
      final initService = AppInitService(
        sessionService: sess,
        authService: remoteAuth,
      );

      final res = await initService.initialize(minDurationMs: 10);
      expect(res.sessionState, SessionState.authenticated);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(detailsCalled, isTrue);

      final cached = await remoteAuth.getUserById('u-start-1');
      expect(
        cached?.profilePhotoUrl,
        '$expectedBase/uploaded/image/userPhotos/cutout_startup.png',
      );
    });
  });
}
