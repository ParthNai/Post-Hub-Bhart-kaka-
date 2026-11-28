import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:panchayat_post/core/constants/app_colors.dart';
import 'package:panchayat_post/core/routes/app_routes.dart';
import 'package:panchayat_post/core/services/app_config_service.dart';
import 'package:panchayat_post/features/festivals/domain/models/festival_item.dart';

class _GreetingCategoryItem {
  const _GreetingCategoryItem({
    required this.id,
    required this.name,
    required this.imageUrls,
  });

  final String id;
  final String name;
  final List<String> imageUrls;
}

/// Displays Greeting categories from Admin (`/adminapi/greetings`)
/// and all greeting poster templates for each sub-option.
class GreetingsScreen extends StatefulWidget {
  const GreetingsScreen({super.key});

  @override
  State<GreetingsScreen> createState() => _GreetingsScreenState();
}

class _GreetingsScreenState extends State<GreetingsScreen> {
  bool _isLoading = true;
  String _selectedGreetingId = 'all';
  List<_GreetingCategoryItem> _greetings = const [];

  @override
  void initState() {
    super.initState();
    _loadGreetings();
  }

  Future<void> _loadGreetings() async {
    try {
      final base = AppConfigService.instance.serverBaseUrl
          .replaceAll(RegExp(r'/+$'), '');
      final res = await http
          .get(
            Uri.parse('$base/adminapi/greetings'),
            headers: const {'Accept': 'application/json'},
          )
          .timeout(const Duration(seconds: 8));

      if (res.statusCode == 200) {
        final decoded = jsonDecode(res.body);
        final list = decoded is Map && decoded['data'] is List
            ? decoded['data'] as List
            : const [];

        final loaded = <_GreetingCategoryItem>[];
        for (final raw in list) {
          if (raw is! Map) continue;
          final id = (raw['id'] ?? raw['_id'] ?? '').toString();
          final name = (raw['greetingName'] ?? '').toString().trim();
          if (id.isEmpty || name.isEmpty) continue;

          final imgRes = await http
              .get(
                Uri.parse('$base/adminapi/greetings/getimages?id=$id'),
                headers: const {'Accept': 'application/json'},
              )
              .timeout(const Duration(seconds: 6));

          final urls = <String>[];
          if (imgRes.statusCode == 200) {
            final imgDecoded = jsonDecode(imgRes.body);
            final paths = imgDecoded is Map && imgDecoded['data'] is List
                ? imgDecoded['data'] as List
                : const [];
            for (final p in paths) {
              final resolved =
                  AppConfigService.instance.resolveMediaUrl(p?.toString());
              if (resolved.isNotEmpty) urls.add(resolved);
            }
          }
          loaded.add(_GreetingCategoryItem(id: id, name: name, imageUrls: urls));
        }

        if (mounted) {
          setState(() {
            _greetings = loaded;
            _isLoading = false;
          });
        }
        return;
      }
    } catch (e) {
      debugPrint('Failed to load greetings: $e');
    }
    if (mounted) {
      setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final visibleGroups = _selectedGreetingId == 'all'
        ? _greetings
        : _greetings.where((g) => g.id == _selectedGreetingId).toList();

    final templates =
        <({String greetingId, String title, String imageUrl, List<String> groupUrls})>[];
    for (final g in visibleGroups) {
      for (final url in g.imageUrls) {
        templates.add((
          greetingId: g.id,
          title: g.name,
          imageUrl: url,
          groupUrls: g.imageUrls,
        ));
      }
    }

    return Scaffold(
      backgroundColor: const Color(0xFFFCFCFD),
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0.5,
        foregroundColor: AppColors.textNavy,
        title: const Text(
          'Greetings',
          style: TextStyle(fontWeight: FontWeight.w800, fontSize: 17),
        ),
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_greetings.isNotEmpty)
                  SizedBox(
                    height: 52.0,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16.0,
                        vertical: 8.0,
                      ),
                      itemCount: _greetings.length + 1,
                      separatorBuilder: (_, _) => const SizedBox(width: 8.0),
                      itemBuilder: (context, index) {
                        final isAll = index == 0;
                        final id = isAll ? 'all' : _greetings[index - 1].id;
                        final label = isAll ? 'All' : _greetings[index - 1].name;
                        final selected = _selectedGreetingId == id;
                        return GestureDetector(
                          onTap: () => setState(() => _selectedGreetingId = id),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14.0,
                              vertical: 7.0,
                            ),
                            decoration: BoxDecoration(
                              color: selected
                                  ? const Color(0xFF6D28D9)
                                  : const Color(0xFFF3E8FF),
                              borderRadius: BorderRadius.circular(20.0),
                            ),
                            child: Text(
                              label,
                              style: TextStyle(
                                fontSize: 12.0,
                                fontWeight: FontWeight.w700,
                                color: selected
                                    ? Colors.white
                                    : const Color(0xFF4C1D95),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                Expanded(
                  child: templates.isEmpty
                      ? const Center(
                          child: Text(
                            'No greeting templates uploaded yet.',
                            style: TextStyle(
                              fontSize: 14.0,
                              fontWeight: FontWeight.w600,
                              color: Color(0xFF64748B),
                            ),
                          ),
                        )
                      : GridView.builder(
                          padding: const EdgeInsets.all(16.0),
                          itemCount: templates.length,
                          gridDelegate:
                              const SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: 2,
                            crossAxisSpacing: 12.0,
                            mainAxisSpacing: 12.0,
                            childAspectRatio: 0.95,
                          ),
                          itemBuilder: (context, index) {
                            final item = templates[index];
                            return InkWell(
                              borderRadius: BorderRadius.circular(16.0),
                              onTap: () {
                                final orderedUrls = <String>[
                                  item.imageUrl,
                                  ...item.groupUrls
                                      .where((u) => u != item.imageUrl),
                                ];
                                final festivalItem = FestivalItem(
                                  id: 'greeting_${item.greetingId}',
                                  name: item.title,
                                  nameGu: item.title,
                                  nameHi: item.title,
                                  dateDisplay: 'Greeting',
                                  category: 'greetings',
                                  categoryName: 'Greetings',
                                  imageAsset: item.imageUrl,
                                  isEditable: true,
                                  templateCount: orderedUrls.length,
                                  posterTemplates: [
                                    for (var i = 0; i < orderedUrls.length; i++)
                                      FestivalPosterTemplate(
                                        id: 'greeting_${item.greetingId}_$i',
                                        title: item.title,
                                        imageAsset: orderedUrls[i],
                                      ),
                                  ],
                                );
                                Navigator.of(context).pushNamed(
                                  AppRoutes.festivalDetail,
                                  arguments: festivalItem,
                                );
                              },
                              child: Container(
                                decoration: BoxDecoration(
                                  color: const Color(0xFFF8FAFC),
                                  borderRadius: BorderRadius.circular(16.0),
                                  border: Border.all(
                                    color: const Color(0xFFE2E8F0),
                                  ),
                                ),
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(16.0),
                                  child: Image.network(
                                    item.imageUrl,
                                    fit: BoxFit.contain,
                                    errorBuilder: (_, _, _) => const Center(
                                      child: Icon(
                                        Icons.image_not_supported_outlined,
                                        color: Color(0xFF94A3B8),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                ),
              ],
            ),
    );
  }
}
