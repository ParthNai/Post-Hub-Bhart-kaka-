import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:panchayat_post/core/localization/locale_controller.dart';
import 'package:panchayat_post/core/routes/app_routes.dart';
import 'package:panchayat_post/core/services/app_config_service.dart';
import 'package:panchayat_post/core/services/session_service.dart';
import 'package:panchayat_post/core/widgets/responsive_layout.dart';
import 'package:panchayat_post/features/auth/data/auth_service.dart';
import 'package:panchayat_post/features/subscription/data/subscription_service.dart';
import 'package:url_launcher/url_launcher.dart';

/// Resolves the logged-in user's Unique ID even when callers omit [explicitUniqueId].
Future<String> resolveSupportUniqueId(String? explicitUniqueId) async {
  final direct = explicitUniqueId?.trim() ?? '';
  if (direct.isNotEmpty && direct.toUpperCase() != 'N/A') {
    return direct;
  }

  final subUid = SubscriptionService.instance.currentStatus?.uniqueId?.trim() ?? '';
  if (subUid.isNotEmpty) {
    return subUid;
  }

  try {
    final cachedUser = await AuthService().getCurrentUser(refreshRemote: false);
    final cachedUid = cachedUser?.uniqueId?.trim() ?? '';
    if (cachedUid.isNotEmpty) {
      return cachedUid;
    }
  } catch (_) {}

  try {
    final freshUser = await AuthService().getCurrentUser();
    final freshUid = freshUser?.uniqueId?.trim() ?? '';
    if (freshUid.isNotEmpty) {
      return freshUid;
    }
  } catch (_) {}

  try {
    final sessionUid = (await SessionService().getUserId())?.trim() ?? '';
    if (sessionUid.isNotEmpty && !sessionUid.contains(' ')) {
      return sessionUid;
    }
  } catch (_) {}

  return '';
}

/// Opens WhatsApp support chat pre-filled with the user's Unique ID using Admin settings.
/// Never falls back to a hardcoded personal number.
Future<void> openWhatsAppSupport({
  String? uniqueId,
  BuildContext? context,
}) async {
  var config = AppConfigService.instance.config;
  if (config.whatsappDigits.isEmpty) {
    await AppConfigService.instance.fetchSupportSettings();
    config = AppConfigService.instance.config;
  }

  final rawDigits = config.whatsappDigits.replaceAll(RegExp(r'[^0-9]'), '');
  if (rawDigits.isEmpty) {
    if (context != null && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('WhatsApp support is currently unavailable.'),
        ),
      );
    }
    return;
  }

  final uid = await resolveSupportUniqueId(uniqueId);
  final rawMsg = config.supportDefaultMessage.isNotEmpty
      ? config.supportDefaultMessage
      : 'Hello Admin, I need help with PanchayatPost. My User ID: {{uniqueId}}';
  final message = rawMsg.replaceAll('{{uniqueId}}', uid.isNotEmpty ? uid : 'N/A');
  final encoded = Uri.encodeComponent(message);

  final waUri = Uri.parse('https://wa.me/$rawDigits?text=$encoded');
  if (await canLaunchUrl(waUri)) {
    final launched = await launchUrl(waUri, mode: LaunchMode.externalApplication);
    if (launched) return;
  }

  final appUri = Uri.parse('whatsapp://send?phone=$rawDigits&text=$encoded');
  if (await canLaunchUrl(appUri)) {
    await launchUrl(appUri, mode: LaunchMode.externalApplication);
  }
}

/// Shows the dynamic Help & Support bottom sheet using Admin support settings.
Future<void> showHelpSupportSheet(
  BuildContext context, {
  String? uniqueId,
}) async {
  var config = AppConfigService.instance.config;
  if (config.whatsappDigits.isEmpty) {
    await AppConfigService.instance.fetchSupportSettings();
    config = AppConfigService.instance.config;
  }
  if (!context.mounted) return;

  final showWhatsapp =
      config.supportShowInHelpPage && config.whatsappDigits.isNotEmpty;
  final displayNumber = config.adminWhatsappNumber.isNotEmpty
      ? config.adminWhatsappNumber
      : '+${config.whatsappDigits}';
  final supportEmail = config.supportEmail.isNotEmpty
      ? config.supportEmail
      : 'panchayatpost108@gmail.com';

  await showAdaptiveModalSheet<void>(
    context: context,
    isScrollControlled: true,
    desktopMaxWidth: 480.0,
    backgroundColor: Colors.white,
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
                  decoration: BoxDecoration(
                    color: const Color(0xFFEEE8FA),
                    borderRadius: BorderRadius.circular(12.0),
                  ),
                  child: const Icon(
                    Icons.headset_mic_outlined,
                    color: Color(0xFF7654C8),
                    size: 22.0,
                  ),
                ),
                const SizedBox(width: 12.0),
                const Expanded(
                  child: Text(
                    'Help & Support',
                    style: TextStyle(
                      fontSize: 17.0,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF252238),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16.0),
            if (showWhatsapp) ...[
              Container(
                padding: const EdgeInsets.all(14.0),
                decoration: BoxDecoration(
                  color: const Color(0xFFF0FDF4),
                  borderRadius: BorderRadius.circular(14.0),
                  border: Border.all(color: const Color(0xFFBBF7D0)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(
                          Icons.chat_rounded,
                          color: Color(0xFF16A34A),
                          size: 20.0,
                        ),
                        const SizedBox(width: 8.0),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'WhatsApp Support',
                                style: TextStyle(
                                  fontSize: 14.0,
                                  fontWeight: FontWeight.w800,
                                  color: Color(0xFF14532D),
                                ),
                              ),
                              Text(
                                displayNumber,
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                  color: Color(0xFF15803D),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12.0),
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF25D366),
                        foregroundColor: Colors.white,
                        minimumSize: const Size(double.infinity, 42.0),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10.0),
                        ),
                      ),
                      onPressed: () {
                        Navigator.of(ctx).pop();
                        openWhatsAppSupport(
                          uniqueId: uniqueId,
                          context: context,
                        );
                      },
                      icon: const Icon(Icons.chat_rounded, size: 18.0),
                      label: const Text(
                        'Chat on WhatsApp',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14.0),
            ],
            Row(
              children: [
                const Icon(
                  Icons.mail_outline_rounded,
                  size: 18.0,
                  color: Color(0xFF858194),
                ),
                const SizedBox(width: 8.0),
                Expanded(
                  child: Text(
                    'Email: $supportEmail',
                    style: const TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF252238),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8.0),
            const Text(
              'Our support team is available Monday to Friday, 9 AM – 6 PM IST.',
              style: TextStyle(
                fontSize: 12.5,
                color: Color(0xFF858194),
                height: 1.4,
              ),
            ),
            const SizedBox(height: 16.0),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF7654C8),
                foregroundColor: Colors.white,
                minimumSize: const Size(double.infinity, 44.0),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12.0),
                ),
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

/// Opens the Buy Frames modal (dialog on desktop, bottom sheet on mobile) backed by `/api/app/config` or `/api/app/frame-store`.
void showBuyFramesSheet(BuildContext context, {String? uniqueId}) {
  showAdaptiveModalSheet<void>(
    context: context,
    isScrollControlled: true,
    desktopMaxWidth: 940.0,
    desktopHeightFactor: 0.86,
    backgroundColor: Colors.white,
    builder: (ctx) => BuyFramesSheet(uniqueId: uniqueId),
  );
}

/// Shared bottom navigation bar across all app screens:
/// Index 0: Home
/// Index 2: Buy Frames (modal popup)
/// Index 3: My Designs
/// Index 4: Profile
class PanchayatBottomNavBar extends StatelessWidget {
  const PanchayatBottomNavBar({
    super.key,
    required this.selectedIndex,
    this.uniqueId,
    this.onTapOverride,
  });

  final int selectedIndex;
  final String? uniqueId;
  final void Function(int index)? onTapOverride;

  void _handleTap(BuildContext context, int index) {
    if (onTapOverride != null) {
      onTapOverride!(index);
      return;
    }
    if (index == 0) {
      if (selectedIndex == 0) return;
      Navigator.of(context).pushNamedAndRemoveUntil(
        AppRoutes.festivals,
        (route) => false,
      );
    } else if (index == 2) {
      showBuyFramesSheet(context, uniqueId: uniqueId);
    } else if (index == 3) {
      if (selectedIndex == 3) return;
      Navigator.of(context).pushReplacementNamed(AppRoutes.myDesigns);
    } else if (index == 4) {
      if (selectedIndex == 4) return;
      Navigator.of(context).pushNamed(AppRoutes.profile);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (isDesktopViewport(context)) return const SizedBox.shrink();
    final strings = LocaleScope.of(context).strings;

    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(20.0)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.08),
            blurRadius: 10,
            offset: const Offset(0, -3),
          ),
        ],
      ),
      padding: const EdgeInsets.symmetric(horizontal: 4.0, vertical: 6.0),
      child: Row(
        children: [
          Expanded(
            child: _NavItem(
              label: strings.navHome,
              icon: Icons.home_rounded,
              isSelected: selectedIndex == 0,
              onTap: () => _handleTap(context, 0),
            ),
          ),
          Expanded(
            child: _NavItem(
              label: 'Buy Frames',
              icon: Icons.shopping_bag_outlined,
              isSelected: selectedIndex == 2,
              onTap: () => _handleTap(context, 2),
            ),
          ),
          Expanded(
            child: _NavItem(
              label: strings.navMyDesigns,
              icon: Icons.photo_library_outlined,
              isSelected: selectedIndex == 3,
              onTap: () => _handleTap(context, 3),
            ),
          ),
          Expanded(
            child: _NavItem(
              label: strings.navProfile,
              icon: selectedIndex == 4
                  ? Icons.person_rounded
                  : Icons.person_outline_rounded,
              isSelected: selectedIndex == 4,
              onTap: () => _handleTap(context, 4),
            ),
          ),
        ],
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  const _NavItem({
    required this.label,
    required this.icon,
    required this.isSelected,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = isSelected ? const Color(0xFF6D28D9) : const Color(0xFF64748B);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16.0),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 4.0, vertical: 6.0),
        decoration: isSelected
            ? BoxDecoration(
                color: const Color(0xFFEDE9FE),
                borderRadius: BorderRadius.circular(20.0),
              )
            : null,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 22.0, color: color),
            const SizedBox(height: 2.0),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                label,
                maxLines: 1,
                style: TextStyle(
                  fontSize: 11.0,
                  fontWeight: isSelected ? FontWeight.w800 : FontWeight.w500,
                  color: color,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class BuyFramesSheet extends StatefulWidget {
  const BuyFramesSheet({super.key, this.uniqueId});
  final String? uniqueId;

  @override
  State<BuyFramesSheet> createState() => _BuyFramesSheetState();
}

class _BuyFramesSheetState extends State<BuyFramesSheet> {
  bool _loading = true;
  String _title = 'Buy Frames';
  String _subtitle = 'Premium election & personal frames';
  String _buyButtonLabel = 'Order on WhatsApp';
  String _defaultOrderMessage =
      'Hi! I want to order "{{frameTitle}}" (₹{{price}}). My ID: #{{uniqueId}}';
  String _whatsappDigits = '';
  List<Map<String, dynamic>> _items = [];

  @override
  void initState() {
    super.initState();
    _loadFrameStore();
  }

  Future<void> _loadFrameStore() async {
    final config = AppConfigService.instance.config;
    final fs = config.frameStore;
    if (fs != null) {
      _applyFrameStore(fs);
    } else {
      await AppConfigService.instance.refreshConfig();
      final refreshed = AppConfigService.instance.config;
      if (refreshed.frameStore != null) {
        _applyFrameStore(refreshed.frameStore!);
      } else {
        try {
          final base = AppConfigService.instance.serverBaseUrl
              .replaceAll(RegExp(r'/+$'), '');
          final res = await http
              .get(Uri.parse('$base/api/app/frame-store'))
              .timeout(const Duration(seconds: 10));
          if (res.statusCode == 200) {
            final decoded = jsonDecode(res.body);
            if (decoded is Map<String, dynamic>) {
              final data = decoded['data'] is Map<String, dynamic>
                  ? decoded['data'] as Map<String, dynamic>
                  : decoded;
              final store = data['frameStore'] is Map<String, dynamic>
                  ? data['frameStore'] as Map<String, dynamic>
                  : data;
              _applyFrameStore(store);
            }
          }
        } catch (_) {}
      }
    }
    if (mounted) setState(() => _loading = false);
  }

  void _applyFrameStore(Map<String, dynamic> fs) {
    _title = fs['popupTitle']?.toString() ?? 'Buy Frames';
    _subtitle =
        fs['popupSubtitle']?.toString() ?? 'Premium election & personal frames';
    _buyButtonLabel = fs['buyButtonLabel']?.toString() ?? 'Order on WhatsApp';
    _defaultOrderMessage =
        fs['defaultOrderMessage']?.toString() ?? _defaultOrderMessage;
    _whatsappDigits = fs['whatsappDigits']?.toString() ??
        AppConfigService.instance.config.whatsappDigits;
    final rawItems = fs['activeItems'];
    if (rawItems is List) {
      _items = rawItems
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    }
  }

  Future<void> _orderFrame(Map<String, dynamic> item) async {
    final uid = await resolveSupportUniqueId(widget.uniqueId);
    final title = item['title']?.toString() ?? '';
    final price = item['price']?.toString() ?? '';
    final imgUrl = item['imageUrl']?.toString() ?? '';
    final digits = _whatsappDigits.isNotEmpty
        ? _whatsappDigits
        : AppConfigService.instance.config.whatsappDigits;
    if (digits.isEmpty) return;

    final msg = _defaultOrderMessage
        .replaceAll('{{frameTitle}}', title)
        .replaceAll('{{price}}', price)
        .replaceAll('{{uniqueId}}', uid.isNotEmpty ? uid : 'N/A')
        .replaceAll('{{imageUrl}}', imgUrl);

    final uri = Uri.parse(
      'https://wa.me/$digits?text=${Uri.encodeComponent(msg)}',
    );
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  void _showFramePreviewDialog({
    required Map<String, dynamic> item,
    required String imgUrl,
    required String title,
    required String price,
    required String badge,
    required String desc,
  }) {
    showDialog<void>(
      context: context,
      builder: (dialogCtx) => Dialog(
        backgroundColor: Colors.white,
        insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 8, 4),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (badge.isNotEmpty)
                          Container(
                            margin: const EdgeInsets.only(bottom: 4),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFFFEF3C7),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              badge,
                              style: const TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFFD97706),
                              ),
                            ),
                          ),
                        Text(
                          title.isNotEmpty ? title : 'Frame Preview',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF1E293B),
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close_rounded),
                    onPressed: () => Navigator.of(dialogCtx).pop(),
                  ),
                ],
              ),
            ),
            Flexible(
              child: Container(
                constraints: const BoxConstraints(maxHeight: 420),
                margin: const EdgeInsets.symmetric(horizontal: 16),
                decoration: BoxDecoration(
                  color: const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                ),
                clipBehavior: Clip.antiAlias,
                child: imgUrl.isNotEmpty
                    ? InteractiveViewer(
                        minScale: 1.0,
                        maxScale: 4.0,
                        child: Image.network(
                          imgUrl,
                          fit: BoxFit.contain,
                          errorBuilder: (_, _, _) => const Center(
                            child: Icon(
                              Icons.image_outlined,
                              size: 64,
                              color: Color(0xFFCBD5E1),
                            ),
                          ),
                        ),
                      )
                    : const Center(
                        child: Icon(
                          Icons.image_outlined,
                          size: 64,
                          color: Color(0xFFCBD5E1),
                        ),
                      ),
              ),
            ),
            if (desc.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
                child: Text(
                  desc,
                  style: const TextStyle(
                    fontSize: 12.5,
                    color: Color(0xFF64748B),
                  ),
                ),
              ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  Text(
                    price.isNotEmpty ? '₹$price' : 'Free',
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w900,
                      color: Color(0xFF16A34A),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: () => _orderFrame(item),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF25D366),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(24),
                        ),
                        elevation: 0,
                      ),
                      icon: const Icon(Icons.chat_rounded, size: 18),
                      label: Text(
                        _buyButtonLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 13,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDesktop = isDesktopViewport(context);

    Widget buildContent(ScrollController? scrollCtrl) {
      return Container(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: isDesktop
              ? BorderRadius.circular(24)
              : const BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: Column(
          children: [
            if (!isDesktop) ...[
              const SizedBox(height: 10),
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: const Color(0xFFCBD5E1),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 14),
            ] else
              const SizedBox(height: 18),
            if (isDesktop)
              Container(
                margin: const EdgeInsets.fromLTRB(20, 16, 20, 10),
                padding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 14,
                ),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [Color(0xFFEFF6FF), Color(0xFFE0E7FF)],
                  ),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Icon(
                        Icons.shopping_cart_outlined,
                        color: Color(0xFF2563EB),
                        size: 24,
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _title,
                            style: const TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w900,
                              color: Color(0xFF1E293B),
                            ),
                          ),
                          Text(
                            _subtitle,
                            style: const TextStyle(
                              fontSize: 12.5,
                              color: Color(0xFF475569),
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close_rounded),
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ],
                ),
              )
            else ...[
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _title,
                            style: const TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w900,
                              color: Color(0xFF1E293B),
                            ),
                          ),
                          Text(
                            _subtitle,
                            style: const TextStyle(
                              fontSize: 12,
                              color: Color(0xFF64748B),
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close_rounded),
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ],
                ),
              ),
              const Divider(height: 20),
            ],
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _items.isEmpty
                      ? Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.shopping_bag_outlined,
                                size: 48,
                                color: Color(0xFF94A3B8),
                              ),
                              const SizedBox(height: 12),
                              const Text(
                                'No frames available right now.',
                                style: TextStyle(color: Color(0xFF64748B)),
                              ),
                              const SizedBox(height: 8),
                              TextButton.icon(
                                onPressed: () => openWhatsAppSupport(
                                  uniqueId: widget.uniqueId,
                                ),
                                icon: const Icon(
                                  Icons.chat_rounded,
                                  color: Color(0xFF25D366),
                                ),
                                label: const Text('Ask on WhatsApp'),
                              ),
                            ],
                          ),
                        )
                      : GridView.builder(
                          controller: scrollCtrl,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 4,
                          ),
                          gridDelegate:
                              SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: responsiveGridColumns(
                              context,
                              mobile: 2,
                              desktop: 3,
                              wideDesktop: 4,
                            ),
                            crossAxisSpacing: 12,
                            mainAxisSpacing: 12,
                            childAspectRatio: 0.56,
                          ),
                          itemCount: _items.length,
                          itemBuilder: (ctx, i) {
                            final item = _items[i];
                            final imgUrl =
                                AppConfigService.instance.resolveMediaUrl(
                              item['imageUrl']?.toString() ?? '',
                            );
                            final title = item['title']?.toString() ?? '';
                            final price = item['price']?.toString() ?? '';
                            final badge = item['badge']?.toString() ?? '';
                            final desc = item['description']?.toString() ?? '';

                            return Container(
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(16),
                                border: Border.all(
                                  color: const Color(0xFFE2E8F0),
                                ),
                                boxShadow: [
                                  BoxShadow(
                                    color: Colors.black.withValues(alpha: 0.05),
                                    blurRadius: 8,
                                    offset: const Offset(0, 2),
                                  ),
                                ],
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Expanded(
                                    child: GestureDetector(
                                      onTap: () => _showFramePreviewDialog(
                                        item: item,
                                        imgUrl: imgUrl,
                                        title: title,
                                        price: price,
                                        badge: badge,
                                        desc: desc,
                                      ),
                                      child: ClipRRect(
                                        borderRadius: const BorderRadius.vertical(
                                          top: Radius.circular(16),
                                        ),
                                        child: Stack(
                                          fit: StackFit.expand,
                                          children: [
                                            Container(
                                              color: const Color(0xFFF8FAFC),
                                              child: imgUrl.isNotEmpty
                                                  ? Image.network(
                                                      imgUrl,
                                                      fit: BoxFit.contain,
                                                      cacheWidth: 320,
                                                      errorBuilder: (_, _, _) =>
                                                          const Icon(
                                                        Icons.image_outlined,
                                                        size: 48,
                                                        color: Color(0xFFCBD5E1),
                                                      ),
                                                    )
                                                  : const Icon(
                                                      Icons.image_outlined,
                                                      size: 48,
                                                      color: Color(0xFFCBD5E1),
                                                    ),
                                            ),
                                            Positioned(
                                              top: 6,
                                              right: 6,
                                              child: Container(
                                                padding: const EdgeInsets.all(4),
                                                decoration: BoxDecoration(
                                                  color: Colors.black.withValues(
                                                    alpha: 0.45,
                                                  ),
                                                  shape: BoxShape.circle,
                                                ),
                                                child: const Icon(
                                                  Icons.zoom_in_rounded,
                                                  size: 14,
                                                  color: Colors.white,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                  Padding(
                                    padding: const EdgeInsets.all(10),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        if (badge.isNotEmpty)
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 6,
                                              vertical: 2,
                                            ),
                                            decoration: BoxDecoration(
                                              color: const Color(0xFFFEF3C7),
                                              borderRadius:
                                                  BorderRadius.circular(6),
                                            ),
                                            child: Text(
                                              badge,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                fontSize: 9,
                                                fontWeight: FontWeight.w700,
                                                color: Color(0xFFD97706),
                                              ),
                                            ),
                                          ),
                                        if (badge.isNotEmpty)
                                          const SizedBox(height: 4),
                                        Text(
                                          title,
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontSize: 13,
                                            fontWeight: FontWeight.w700,
                                            color: Color(0xFF1E293B),
                                          ),
                                        ),
                                        if (desc.isNotEmpty) ...[
                                          const SizedBox(height: 2),
                                          Text(
                                            desc,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              fontSize: 10,
                                              color: Color(0xFF64748B),
                                            ),
                                          ),
                                        ],
                                        const SizedBox(height: 6),
                                        Row(
                                          mainAxisAlignment:
                                              MainAxisAlignment.spaceBetween,
                                          children: [
                                            Flexible(
                                              child: Text(
                                                price.isNotEmpty
                                                    ? '₹$price'
                                                    : 'Free',
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: const TextStyle(
                                                  fontSize: 14,
                                                  fontWeight: FontWeight.w900,
                                                  color: Color(0xFF16A34A),
                                                ),
                                              ),
                                            ),
                                            const SizedBox(width: 4),
                                            Flexible(
                                              flex: 2,
                                              child: GestureDetector(
                                                onTap: () => _orderFrame(item),
                                                child: Container(
                                                  padding:
                                                      const EdgeInsets.symmetric(
                                                    horizontal: 7,
                                                    vertical: 5,
                                                  ),
                                                  decoration: BoxDecoration(
                                                    color:
                                                        const Color(0xFF25D366),
                                                    borderRadius:
                                                        BorderRadius.circular(20),
                                                  ),
                                                  child: Row(
                                                    mainAxisSize:
                                                        MainAxisSize.min,
                                                    children: [
                                                      const Icon(
                                                        Icons.chat_rounded,
                                                        color: Colors.white,
                                                        size: 12,
                                                      ),
                                                      const SizedBox(width: 3),
                                                      Flexible(
                                                        child: Text(
                                                          _buyButtonLabel,
                                                          maxLines: 1,
                                                          overflow: TextOverflow
                                                              .ellipsis,
                                                          style: const TextStyle(
                                                            fontSize: 9,
                                                            fontWeight:
                                                                FontWeight.w700,
                                                            color: Colors.white,
                                                          ),
                                                        ),
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
            ),
          ],
        ),
      );
    }

    if (isDesktop) {
      return buildContent(null);
    }

    return DraggableScrollableSheet(
      initialChildSize: 0.85,
      maxChildSize: 0.95,
      expand: false,
      builder: (ctx, scrollCtrl) => buildContent(scrollCtrl),
    );
  }
}
