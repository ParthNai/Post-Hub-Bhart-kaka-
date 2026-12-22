import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:panchayat_post/core/routes/app_routes.dart';
import 'package:panchayat_post/features/festivals/domain/models/festival_item.dart';
import 'package:panchayat_post/features/festivals/presentation/screens/greetings_screen.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Greeting card navigation preserves its image regions', (
    tester,
  ) async {
    const greetingId = '66890efd6a416e78453742a0';
    const imageId = '6b0ef011b9231ebc05162c0f';
    final requests = <Uri>[];
    final apiAuthorizationHeaders = <String>[];
    final client = MockClient((request) async {
      requests.add(request.url);
      if (request.url.path == '/api/greetings' ||
          request.url.path == '/api/imageeditor') {
        apiAuthorizationHeaders.add(request.headers['Authorization'] ?? '');
      }
      if (request.url.path == '/adminapi/greetings') {
        return http.Response(
          jsonEncode({
            'data': [
              {'_id': greetingId, 'greetingName': 'Birthday'},
            ],
          }),
          200,
        );
      }
      if (request.url.path == '/api/greetings') {
        return http.Response(
          jsonEncode({
            'data': {
              'images': [
                {
                  '_id': imageId,
                  'path': 'uploaded/image/subcategoryImages/1796141073219.png',
                  'greetingId': greetingId,
                  'imageWidth': 1080,
                  'imageHeight': 1440,
                  'regions': [
                    {
                      'x': 52.42,
                      'y': 30.16,
                      'width': 40.63,
                      'height': 37.89,
                      'type': 'image',
                      'title': 'User Photo',
                      'variableName': 'userPhoto',
                      'properties': {
                        'photoShape': 'rounded',
                        'borderColor': '#FFFFFF',
                        'borderWidth': 2,
                      },
                    },
                  ],
                  'photoRegion': {
                    'x': 52.42,
                    'y': 30.16,
                    'width': 40.63,
                    'height': 37.89,
                    'type': 'image',
                    'title': 'User Photo',
                    'variableName': 'userPhoto',
                    'properties': {
                      'photoShape': 'rounded',
                      'borderColor': '#FFFFFF',
                      'borderWidth': 2,
                    },
                  },
                },
              ],
            },
          }),
          200,
        );
      }
      return http.Response('{}', 404);
    });

    FestivalItem? selectedGreeting;
    await tester.pumpWidget(
      MaterialApp(
        home: GreetingsScreen(
          httpClient: client,
          authTokenProvider: () async => 'test-jwt',
        ),
        onGenerateRoute: (settings) {
          if (settings.name == AppRoutes.festivalDetail) {
            selectedGreeting = settings.arguments as FestivalItem;
            return MaterialPageRoute<void>(
              builder: (_) => const Scaffold(body: Text('Greeting editor')),
            );
          }
          return null;
        },
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Birthday'), findsWidgets);
    await tester.tap(find.byType(InkWell).first);
    await tester.pumpAndSettle();

    final selectedTemplate = selectedGreeting!.posterTemplates.single;
    expect(selectedGreeting!.category, 'greetings');
    expect(selectedGreeting!.greetingId, greetingId);
    expect(selectedTemplate.imageId, imageId);
    expect(selectedTemplate.greetingId, greetingId);
    expect(selectedTemplate.imageWidth, 1080);
    expect(selectedTemplate.imageHeight, 1440);
    expect(selectedTemplate.regions, hasLength(1));
    expect(selectedTemplate.regions!.single['type'], 'image');
    expect(selectedTemplate.regions!.single['isGreetingPhotoRegion'], isNull);
    expect(selectedTemplate.photoRegion?['variableName'], 'userPhoto');
    expect(
      requests.any(
        (uri) =>
            uri.path == '/api/greetings' &&
            uri.queryParameters['id'] == greetingId,
      ),
      isTrue,
    );
    expect(apiAuthorizationHeaders, isNotEmpty);
    expect(apiAuthorizationHeaders, everyElement('Bearer test-jwt'));
  });

  testWidgets('image-editor fallback is scoped to the card missing regions', (
    tester,
  ) async {
    const greetingId = 'greeting-1';
    const imageIdWithFallback = 'image-with-fallback';
    const imageIdWithoutRegions = 'image-without-regions';
    const region = {
      'x': 52.42,
      'y': 30.16,
      'width': 40.63,
      'height': 37.89,
      'type': 'image',
      'title': 'User Photo',
      'variableName': 'userPhoto',
    };
    final requests = <Uri>[];
    final apiAuthorizationHeaders = <String>[];
    final client = MockClient((request) async {
      requests.add(request.url);
      if (request.url.path == '/api/greetings' ||
          request.url.path == '/api/imageeditor') {
        apiAuthorizationHeaders.add(request.headers['Authorization'] ?? '');
      }
      if (request.url.path == '/adminapi/greetings') {
        return http.Response(
          jsonEncode({
            'data': [
              {'_id': greetingId, 'greetingName': 'Birthday'},
            ],
          }),
          200,
        );
      }
      if (request.url.path == '/api/greetings') {
        return http.Response(
          jsonEncode({
            'data': [
              {
                '_id': imageIdWithFallback,
                'path': 'uploaded/image/subcategoryImages/first.png',
                'greetingId': greetingId,
              },
              {
                '_id': imageIdWithoutRegions,
                'path': 'uploaded/image/subcategoryImages/second.png',
                'greetingId': greetingId,
                'regions': [],
                'photoRegion': null,
              },
            ],
          }),
          200,
        );
      }
      if (request.url.path == '/api/imageeditor') {
        return http.Response(
          jsonEncode({
            'data': {
              'images': [
                {
                  '_id': imageIdWithFallback,
                  'regions': [region],
                  'photoRegion': region,
                },
              ],
            },
          }),
          200,
        );
      }
      return http.Response('{}', 404);
    });

    FestivalItem? selectedGreeting;
    await tester.pumpWidget(
      MaterialApp(
        home: GreetingsScreen(
          httpClient: client,
          authTokenProvider: () async => 'test-jwt',
        ),
        onGenerateRoute: (settings) {
          if (settings.name == AppRoutes.festivalDetail) {
            selectedGreeting = settings.arguments as FestivalItem;
            return MaterialPageRoute<void>(
              builder: (_) => const Scaffold(body: Text('Greeting editor')),
            );
          }
          return null;
        },
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byType(InkWell).first);
    await tester.pumpAndSettle();

    final templates = selectedGreeting!.posterTemplates;
    expect(templates, hasLength(2));
    expect(templates.first.imageId, imageIdWithFallback);
    expect(templates.first.regions, hasLength(1));
    expect(templates.first.photoRegion?['variableName'], 'userPhoto');
    expect(templates.last.imageId, imageIdWithoutRegions);
    expect(templates.last.regions, isEmpty);
    expect(templates.last.photoRegion, isNull);
    expect(
      requests.where(
        (uri) =>
            uri.path == '/api/imageeditor' &&
            uri.queryParameters['greetingId'] == greetingId &&
            uri.queryParameters['imageId'] == imageIdWithFallback,
      ),
      hasLength(1),
    );
    expect(
      requests.any(
        (uri) =>
            uri.path == '/api/imageeditor' &&
            uri.queryParameters['imageId'] == imageIdWithoutRegions,
      ),
      isFalse,
    );
    expect(apiAuthorizationHeaders, isNotEmpty);
    expect(apiAuthorizationHeaders, everyElement('Bearer test-jwt'));
  });

  testWidgets('legacy path fallback recovers image id and region metadata', (
    tester,
  ) async {
    const greetingId = 'greeting-legacy';
    const imageId = 'legacy-image-id';
    const imagePath = 'uploaded/image/subcategoryImages/legacy.png';
    const region = {
      'x': 52.42,
      'y': 30.16,
      'width': 40.63,
      'height': 37.89,
      'type': 'image',
      'variableName': 'userPhoto',
    };
    final requests = <http.BaseRequest>[];
    final client = MockClient((request) async {
      requests.add(request);
      if (request.url.path == '/adminapi/greetings') {
        return http.Response(
          jsonEncode({
            'data': [
              {'_id': greetingId, 'greetingName': 'Birthday'},
            ],
          }),
          200,
        );
      }
      if (request.url.path == '/api/greetings') {
        return http.Response('{}', 401);
      }
      if (request.url.path == '/adminapi/greetings/getimages') {
        return http.Response(
          jsonEncode({
            'data': [imagePath],
          }),
          200,
        );
      }
      if (request.url.path == '/api/imageeditor') {
        return http.Response(
          jsonEncode({
            'data': {
              'images': [
                {
                  '_id': imageId,
                  'path': imagePath,
                  'regions': [region],
                  'photoRegion': region,
                },
              ],
            },
          }),
          200,
        );
      }
      return http.Response('{}', 404);
    });

    FestivalItem? selectedGreeting;
    await tester.pumpWidget(
      MaterialApp(
        home: GreetingsScreen(
          httpClient: client,
          authTokenProvider: () async => 'test-jwt',
        ),
        onGenerateRoute: (settings) {
          if (settings.name == AppRoutes.festivalDetail) {
            selectedGreeting = settings.arguments as FestivalItem;
            return MaterialPageRoute<void>(
              builder: (_) => const Scaffold(body: Text('Greeting editor')),
            );
          }
          return null;
        },
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byType(InkWell).first);
    await tester.pumpAndSettle();

    final template = selectedGreeting!.posterTemplates.single;
    expect(selectedGreeting!.greetingId, greetingId);
    expect(template.greetingId, greetingId);
    expect(template.imageId, imageId);
    expect(template.regions, hasLength(1));
    expect(template.photoRegion?['variableName'], 'userPhoto');

    final editorRequest = requests.singleWhere(
      (request) => request.url.path == '/api/imageeditor',
    );
    expect(editorRequest.url.queryParameters['greetingId'], greetingId);
    expect(editorRequest.url.queryParameters.containsKey('imageId'), isFalse);
    expect(editorRequest.headers['Authorization'], 'Bearer test-jwt');
  });

  testWidgets(
    'omits All filter chip and selects first greeting category by default',
    (tester) async {
      final client = MockClient((request) async {
        if (request.url.path == '/adminapi/greetings') {
          return http.Response(
            jsonEncode({
              'data': [
                {'_id': 'g1', 'greetingName': 'Birthday'},
                {'_id': 'g2', 'greetingName': 'Anniversary'},
              ],
            }),
            200,
          );
        }
        if (request.url.path == '/api/greetings') {
          final gid = request.url.queryParameters['id'];
          return http.Response(
            jsonEncode({
              'data': [
                {
                  '_id': '${gid}_img1',
                  'path': 'uploaded/image/$gid.png',
                  'greetingId': gid,
                  'regions': const [],
                  'photoRegion': null,
                },
              ],
            }),
            200,
          );
        }
        return http.Response('{}', 404);
      });

      await tester.pumpWidget(
        MaterialApp(
          home: GreetingsScreen(
            httpClient: client,
            authTokenProvider: () async => 'test-jwt',
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('All'), findsNothing);
      expect(find.text('Birthday'), findsOneWidget);
      expect(find.text('Anniversary'), findsOneWidget);

      // Only Birthday's image card (1 card) is shown initially; tapping Anniversary switches to its card.
      expect(find.byType(InkWell), findsOneWidget);
      await tester.tap(find.text('Anniversary'));
      await tester.pumpAndSettle();
      expect(find.byType(InkWell), findsOneWidget);
    },
  );
}
