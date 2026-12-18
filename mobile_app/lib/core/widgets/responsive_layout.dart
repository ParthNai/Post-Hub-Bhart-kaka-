import 'package:flutter/material.dart';
import 'package:panchayat_post/core/constants/app_colors.dart';
import 'package:panchayat_post/core/localization/locale_controller.dart';
import 'package:panchayat_post/core/routes/app_routes.dart';
import 'package:panchayat_post/core/widgets/panchayat_bottom_nav.dart';
import 'package:panchayat_post/core/widgets/whatsapp_icon.dart';
import 'package:panchayat_post/features/splash/presentation/widgets/brand_logo_widget.dart';

/// Viewport width threshold where Desktop Web layout activates.
/// Mobile and Tablet layouts below this width remain completely unchanged.
const double kDesktopBreakpoint = 900.0;

bool isDesktopViewport(BuildContext context) {
  return MediaQuery.sizeOf(context).width >= kDesktopBreakpoint;
}

int responsiveGridColumns(
  BuildContext context, {
  int mobile = 2,
  int desktop = 4,
  int wideDesktop = 5,
}) {
  final width = MediaQuery.sizeOf(context).width;
  if (width >= 1320.0) return wideDesktop;
  if (width >= kDesktopBreakpoint) return desktop;
  return mobile;
}

/// Constrains [child] on desktop screens while leaving mobile untouched.
class ResponsiveContentConstraint extends StatelessWidget {
  const ResponsiveContentConstraint({
    super.key,
    required this.child,
    this.maxWidth = 1200.0,
    this.padding = EdgeInsets.zero,
  });

  final Widget child;
  final double maxWidth;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    if (!isDesktopViewport(context)) return child;
    return Align(
      alignment: Alignment.topCenter,
      child: Padding(
        padding: padding,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxWidth),
          child: child,
        ),
      ),
    );
  }
}

/// Wraps scrollable mobile form content inside a crisp elevated desktop card
/// when viewport width >= 900px, keeping mobile (< 900px) pixel-identical.
class ResponsiveFormContainer extends StatelessWidget {
  const ResponsiveFormContainer({
    super.key,
    required this.child,
    this.maxWidth = 540.0,
    this.cardPadding = const EdgeInsets.symmetric(
      horizontal: 32.0,
      vertical: 28.0,
    ),
    this.outerMargin = const EdgeInsets.symmetric(
      horizontal: 24.0,
      vertical: 24.0,
    ),
  });

  final Widget child;
  final double maxWidth;
  final EdgeInsetsGeometry cardPadding;
  final EdgeInsetsGeometry outerMargin;

  @override
  Widget build(BuildContext context) {
    if (!isDesktopViewport(context)) return child;
    return Center(
      child: Container(
        margin: outerMargin,
        constraints: BoxConstraints(maxWidth: maxWidth),
        padding: cardPadding,
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(24.0),
          border: Border.all(color: const Color(0xFFE2E8F0)),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFF0F172A).withValues(alpha: 0.06),
              blurRadius: 16.0,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: child,
      ),
    );
  }
}

/// Soft pastel lavender/blue organic backdrop used on Desktop Web auth & welcome screens.
class DesktopBackdropPainter extends CustomPainter {
  const DesktopBackdropPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final bgPaint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          Color(0xFFF5F3FF),
          Color(0xFFF8FAFC),
          Color(0xFFEEF2FF),
        ],
      ).createShader(Rect.fromLTWH(0, 0, size.width, size.height));
    canvas.drawRect(Rect.fromLTWH(0, 0, size.width, size.height), bgPaint);

    final leftBlob = Paint()
      ..shader = RadialGradient(
        colors: [
          const Color(0xFFDDD6FE).withValues(alpha: 0.75),
          const Color(0xFFEDE9FE).withValues(alpha: 0.0),
        ],
      ).createShader(
        Rect.fromCircle(
          center: Offset(size.width * 0.06, size.height * 0.56),
          radius: size.width * 0.24,
        ),
      );
    canvas.drawCircle(
      Offset(size.width * 0.06, size.height * 0.56),
      size.width * 0.24,
      leftBlob,
    );

    final rightBlob = Paint()
      ..shader = RadialGradient(
        colors: [
          const Color(0xFFE0E7FF).withValues(alpha: 0.8),
          const Color(0xFFEEF2FF).withValues(alpha: 0.0),
        ],
      ).createShader(
        Rect.fromCircle(
          center: Offset(size.width * 0.92, size.height * 0.34),
          radius: size.width * 0.26,
        ),
      );
    canvas.drawCircle(
      Offset(size.width * 0.92, size.height * 0.34),
      size.width * 0.26,
      rightBlob,
    );

    final bottomWave = Paint()
      ..color = const Color(0xFFC4B5FD).withValues(alpha: 0.26)
      ..style = PaintingStyle.fill;
    final path = Path()
      ..moveTo(0, size.height * 0.85)
      ..quadraticBezierTo(
        size.width * 0.25,
        size.height * 0.72,
        size.width * 0.52,
        size.height * 0.88,
      )
      ..quadraticBezierTo(
        size.width * 0.8,
        size.height * 1.0,
        size.width,
        size.height * 0.82,
      )
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();
    canvas.drawPath(path, bottomWave);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Centers a desktop card/panel inside the viewport when width >= 900px.
class DesktopCenteredCardShell extends StatelessWidget {
  const DesktopCenteredCardShell({
    super.key,
    required this.child,
    this.mobileChild,
    this.maxWidth = 580.0,
    this.header,
    this.sideShowcase,
    this.useCard = true,
    this.splitInSingleCard = false,
    this.splitMaxWidth = 1040.0,
    this.splitLeftFlex = 5,
    this.splitRightFlex = 6,
  });

  final Widget child;
  final Widget? mobileChild;
  final double maxWidth;
  final Widget? header;
  final Widget? sideShowcase;
  final bool useCard;
  final bool splitInSingleCard;
  final double splitMaxWidth;
  final int splitLeftFlex;
  final int splitRightFlex;

  @override
  Widget build(BuildContext context) {
    if (!isDesktopViewport(context)) {
      return mobileChild ?? child;
    }

    final Widget contentCard = useCard
        ? Container(
            constraints: BoxConstraints(
              maxWidth: sideShowcase != null ? 520.0 : maxWidth,
            ),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(28.0),
              border: Border.all(color: const Color(0xFFE2E8F0)),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFF4F46E5).withValues(alpha: 0.08),
                  blurRadius: 32.0,
                  offset: const Offset(0, 14),
                ),
              ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(28.0),
              child: child,
            ),
          )
        : ConstrainedBox(
            constraints: BoxConstraints(maxWidth: maxWidth),
            child: child,
          );

    Widget bodyContent;
    if (sideShowcase == null) {
      bodyContent = contentCard;
    } else if (splitInSingleCard) {
      bodyContent = Container(
        constraints: BoxConstraints(maxWidth: splitMaxWidth),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.96),
          borderRadius: BorderRadius.circular(28.0),
          border: Border.all(color: const Color(0xFFE2E8F0)),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFF4F46E5).withValues(alpha: 0.09),
              blurRadius: 34.0,
              offset: const Offset(0, 16),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(28.0),
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(flex: splitLeftFlex, child: sideShowcase!),
                const VerticalDivider(width: 1, color: Color(0xFFE2E8F0)),
                Expanded(flex: splitRightFlex, child: child),
              ],
            ),
          ),
        ),
      );
    } else {
      bodyContent = Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            flex: 5,
            child: Padding(
              padding: const EdgeInsets.only(right: 40.0),
              child: sideShowcase!,
            ),
          ),
          Expanded(
            flex: 5,
            child: Align(
              alignment: Alignment.centerRight,
              child: contentCard,
            ),
          ),
        ],
      );
    }

    return CustomPaint(
      painter: const DesktopBackdropPainter(),
      child: Column(
        children: [
          if (header != null)
            Container(
              width: double.infinity,
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.9),
                border: const Border(
                  bottom: BorderSide(color: Color(0xFFE2E8F0)),
                ),
              ),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1200.0),
                  child: header!,
                ),
              ),
            ),
          Expanded(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(
                  horizontal: 32.0,
                  vertical: 24.0,
                ),
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: sideShowcase != null ? splitMaxWidth : maxWidth,
                  ),
                  child: bodyContent,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Shared unified Desktop Web Top Bar matching the Studio header design:
/// Left: Brand Logo + Panchayat Post | Divider | Section Title & Subtitle
/// Right: Unique ID badge pill, WhatsApp support badge, Notification icon, Avatar dropdown
class DesktopTopHeaderBar extends StatelessWidget {
  const DesktopTopHeaderBar({
    super.key,
    required this.title,
    required this.subtitle,
    this.uniqueId,
    this.onSupportTap,
    this.onNotificationTap,
    this.onProfileTap,
    this.leadingBackButton,
    this.trailingActions = const [],
  });

  final String title;
  final String subtitle;
  final String? uniqueId;
  final VoidCallback? onSupportTap;
  final VoidCallback? onNotificationTap;
  final VoidCallback? onProfileTap;
  final Widget? leadingBackButton;
  final List<Widget> trailingActions;

  @override
  Widget build(BuildContext context) {
    final displayId = (uniqueId != null && uniqueId!.trim().isNotEmpty)
        ? uniqueId!.trim()
        : '—';

    return Container(
      height: 66.0,
      padding: const EdgeInsets.symmetric(horizontal: 24.0),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(bottom: BorderSide(color: Color(0xFFE2E8F0))),
      ),
      child: Row(
        children: [
          if (leadingBackButton != null) ...[
            leadingBackButton!,
            const SizedBox(width: 8.0),
          ],
          const BrandLogoWidget(width: 34.0, height: 34.0),
          const SizedBox(width: 10.0),
          const Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Panchayat',
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w800,
                  height: 1.05,
                  color: AppColors.textNavy,
                ),
              ),
              Text(
                'Post',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  height: 1.05,
                  color: Color(0xFF4F46E5),
                ),
              ),
            ],
          ),
          Container(
            width: 1.0,
            height: 28.0,
            margin: const EdgeInsets.symmetric(horizontal: 16.0),
            color: const Color(0xFFE2E8F0),
          ),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w800,
                    color: AppColors.textNavy,
                  ),
                ),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 11.5,
                    color: Color(0xFF64748B),
                  ),
                ),
              ],
            ),
          ),
          ...trailingActions,
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12.0, vertical: 6.0),
            decoration: BoxDecoration(
              color: const Color(0xFFEEF2FF),
              borderRadius: BorderRadius.circular(20.0),
              border: Border.all(color: const Color(0xFFC7D2FE)),
            ),
            child: Text(
              'ID: #$displayId',
              style: const TextStyle(
                fontSize: 12.0,
                fontWeight: FontWeight.w700,
                color: Color(0xFF4338CA),
              ),
            ),
          ),
          const SizedBox(width: 10.0),
          Tooltip(
            message: 'WhatsApp Support',
            child: InkWell(
              onTap: onSupportTap ??
                  () => openWhatsAppSupport(
                        uniqueId: uniqueId,
                        context: context,
                      ),
              borderRadius: BorderRadius.circular(20.0),
              child: const WhatsAppIcon(size: 34.0),
            ),
          ),
          const SizedBox(width: 8.0),
          Stack(
            clipBehavior: Clip.none,
            children: [
              InkWell(
                onTap: onNotificationTap ??
                    () => Navigator.of(context).pushNamed(AppRoutes.settings),
                borderRadius: BorderRadius.circular(20.0),
                child: Container(
                  width: 36.0,
                  height: 36.0,
                  decoration: BoxDecoration(
                    color: const Color(0xFFF8FAFC),
                    shape: BoxShape.circle,
                    border: Border.all(color: const Color(0xFFE2E8F0)),
                  ),
                  child: const Icon(
                    Icons.notifications_none_rounded,
                    size: 19.0,
                    color: AppColors.textNavy,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(width: 8.0),
          InkWell(
            onTap: onProfileTap ??
                () => Navigator.of(context).pushNamed(AppRoutes.profile),
            borderRadius: BorderRadius.circular(22.0),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 6.0, vertical: 4.0),
              decoration: BoxDecoration(
                color: const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(22.0),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CircleAvatar(
                    radius: 14.0,
                    backgroundColor: Color(0xFFE0E7FF),
                    child: Icon(
                      Icons.person_rounded,
                      size: 17.0,
                      color: Color(0xFF4F46E5),
                    ),
                  ),
                  SizedBox(width: 2.0),
                  Icon(
                    Icons.keyboard_arrow_down_rounded,
                    size: 16.0,
                    color: Color(0xFF64748B),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Persistent desktop left navigation sidebar + centered content container
/// for primary hub screens. On mobile (< 900px), renders [body] untouched.
class DesktopNavigationShell extends StatelessWidget {
  const DesktopNavigationShell({
    super.key,
    required this.selectedIndex,
    required this.body,
    this.uniqueId,
    this.onTapOverride,
    this.maxContentWidth = 1360.0,
    this.activeRouteName,
    this.topBar,
  });

  final int selectedIndex;
  final Widget body;
  final String? uniqueId;
  final void Function(int index)? onTapOverride;
  final double maxContentWidth;
  final String? activeRouteName;
  final Widget? topBar;

  void _navigateToRoute(BuildContext context, String routeName) {
    if (activeRouteName == routeName) return;
    Navigator.of(context).pushNamed(routeName);
  }

  @override
  Widget build(BuildContext context) {
    if (!isDesktopViewport(context)) return body;

    final strings = LocaleScope.of(context).strings;

    return Container(
      color: const Color(0xFFF3F5FB),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Left Desktop Navigation Sidebar
          Container(
            width: 236.0,
            decoration: BoxDecoration(
              color: Colors.white,
              border: const Border(
                right: BorderSide(color: Color(0xFFE2E8F0)),
              ),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFF0F172A).withValues(alpha: 0.03),
                  blurRadius: 12.0,
                  offset: const Offset(2, 0),
                ),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Brand Header
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 18, 16, 14),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: const [
                      BrandLogoWidget(width: 48.0, height: 48.0),
                      SizedBox(height: 8.0),
                      Text(
                        'PANCHAYAT POST',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14.5,
                          letterSpacing: 0.4,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF1D4ED8),
                        ),
                      ),
                      SizedBox(height: 2.0),
                      Text(
                        'Desktop Studio',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF64748B),
                        ),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1, color: Color(0xFFF1F5F9)),
                const SizedBox(height: 12.0),

                // Primary Nav Items
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.symmetric(horizontal: 12.0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _SidebarSectionLabel(label: 'WORKSPACE'),
                        _DesktopSidebarItem(
                          icon: Icons.home_rounded,
                          label: strings.navHome,
                          isSelected:
                              selectedIndex == 0 && activeRouteName == null,
                          onTap: () {
                            if (onTapOverride != null) {
                              onTapOverride!(0);
                            } else {
                              Navigator.of(context).pushNamedAndRemoveUntil(
                                AppRoutes.festivals,
                                (route) => false,
                              );
                            }
                          },
                        ),
                        _DesktopSidebarItem(
                          icon: Icons.shopping_bag_outlined,
                          label: 'Buy Frames',
                          isSelected: selectedIndex == 2,
                          onTap: () {
                            if (onTapOverride != null) {
                              onTapOverride!(2);
                            } else {
                              showBuyFramesSheet(context, uniqueId: uniqueId);
                            }
                          },
                        ),
                        _DesktopSidebarItem(
                          icon: Icons.photo_library_outlined,
                          label: strings.navMyDesigns,
                          isSelected:
                              selectedIndex == 3 && activeRouteName == null,
                          onTap: () {
                            if (onTapOverride != null) {
                              onTapOverride!(3);
                            } else if (selectedIndex != 3) {
                              Navigator.of(
                                context,
                              ).pushReplacementNamed(AppRoutes.myDesigns);
                            }
                          },
                        ),
                        _DesktopSidebarItem(
                          icon: Icons.edit_note_rounded,
                          label: 'Create Poster',
                          isSelected: activeRouteName == AppRoutes.plainPoster,
                          onTap: () =>
                              _navigateToRoute(context, AppRoutes.plainPoster),
                        ),
                        _DesktopSidebarItem(
                          icon: Icons.auto_awesome_rounded,
                          label: 'Greetings',
                          isSelected: activeRouteName == AppRoutes.greetings,
                          onTap: () =>
                              _navigateToRoute(context, AppRoutes.greetings),
                        ),
                        _DesktopSidebarItem(
                          icon: Icons.collections_bookmark_outlined,
                          label: 'My Posters',
                          isSelected: activeRouteName == AppRoutes.myPosters,
                          onTap: () =>
                              _navigateToRoute(context, AppRoutes.myPosters),
                        ),
                        const SizedBox(height: 14.0),
                        _SidebarSectionLabel(label: 'ACCOUNT & SUPPORT'),
                        _DesktopSidebarItem(
                          icon: Icons.person_outline_rounded,
                          label: 'Profile',
                          isSelected: activeRouteName == AppRoutes.profile,
                          onTap: () =>
                              _navigateToRoute(context, AppRoutes.profile),
                        ),
                        _DesktopSidebarItem(
                          icon: Icons.settings_outlined,
                          label: 'Settings',
                          isSelected: activeRouteName == AppRoutes.settings,
                          onTap: () =>
                              _navigateToRoute(context, AppRoutes.settings),
                        ),
                        _DesktopSidebarItem(
                          icon: Icons.workspace_premium_outlined,
                          label: 'Subscription',
                          isSelected: activeRouteName == AppRoutes.subscription,
                          onTap: () =>
                              _navigateToRoute(context, AppRoutes.subscription),
                        ),
                        _DesktopSidebarItem(
                          icon: Icons.download_done_rounded,
                          label: 'Downloads',
                          isSelected:
                              activeRouteName == AppRoutes.myDownloads ||
                              activeRouteName == AppRoutes.exportSuccess,
                          onTap: () =>
                              _navigateToRoute(context, AppRoutes.myDownloads),
                        ),
                      ],
                    ),
                  ),
                ),

                // Promo / Support Card (matching Desktop reference sidebar footer)
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
                  child: Container(
                    padding: const EdgeInsets.all(12.0),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [Color(0xFFEEF2FF), Color(0xFFE0E7FF)],
                      ),
                      borderRadius: BorderRadius.circular(14.0),
                      border: Border.all(color: const Color(0xFFC7D2FE)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Text(
                          'Create Your Own Design',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 12.0,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF3730A3),
                          ),
                        ),
                        const SizedBox(height: 3.0),
                        const Text(
                          'Make your post more special!',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 10.5,
                            color: Color(0xFF4F46E5),
                          ),
                        ),
                        const SizedBox(height: 10.0),
                        FilledButton.icon(
                          onPressed: () => openWhatsAppSupport(
                            uniqueId: uniqueId,
                            context: context,
                          ),
                          icon: const Icon(Icons.chat_rounded, size: 15.0),
                          label: const Text(
                            'WhatsApp Support',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          style: FilledButton.styleFrom(
                            backgroundColor: const Color(0xFF16A34A),
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(vertical: 9.0),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10.0),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),

          // Main Centered Workspace
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ?topBar,
                Expanded(
                  child: Center(
                    child: ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: maxContentWidth),
                      child: Container(
                        color: const Color(0xFFF6F7FC),
                        child: body,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SidebarSectionLabel extends StatelessWidget {
  const _SidebarSectionLabel({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 6),
      child: Text(
        label,
        style: const TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.8,
          color: Color(0xFF94A3B8),
        ),
      ),
    );
  }
}

class _DesktopSidebarItem extends StatelessWidget {
  const _DesktopSidebarItem({
    required this.icon,
    required this.label,
    required this.isSelected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final textColor = isSelected ? Colors.white : const Color(0xFF334155);

    return Padding(
      padding: const EdgeInsets.only(bottom: 4.0),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: Material(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(12.0),
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(12.0),
            child: Ink(
              decoration: BoxDecoration(
                gradient: isSelected
                    ? const LinearGradient(
                        begin: Alignment.centerLeft,
                        end: Alignment.centerRight,
                        colors: [Color(0xFF3B5BDB), Color(0xFF7048E8)],
                      )
                    : null,
                borderRadius: BorderRadius.circular(12.0),
                boxShadow: isSelected
                    ? [
                        BoxShadow(
                          color: const Color(0xFF4F46E5).withValues(alpha: 0.25),
                          blurRadius: 10.0,
                          offset: const Offset(0, 4),
                        ),
                      ]
                    : null,
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12.0,
                  vertical: 10.5,
                ),
                child: Row(
                  children: [
                    Icon(icon, size: 19.0, color: textColor),
                    const SizedBox(width: 11.0),
                    Expanded(
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight:
                              isSelected ? FontWeight.w700 : FontWeight.w600,
                          color: textColor,
                        ),
                      ),
                    ),
                    if (isSelected)
                      const Icon(
                        Icons.chevron_right_rounded,
                        size: 16.0,
                        color: Colors.white70,
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Two-pane studio layout for Desktop editors and export/preview screens:
/// - Default: canvasPane (left/center) + controlsPane (right).
/// - When [controlsFirst] is true: rounded white controls card (left) +
///   rounded white live-preview card (right), matching studio mockups.
class DesktopStudioWorkspace extends StatelessWidget {
  const DesktopStudioWorkspace({
    super.key,
    required this.canvasPane,
    required this.controlsPane,
    this.header,
    this.sidebarWidth = 430.0,
    this.canvasBackground = const Color(0xFFF3F5FB),
    this.controlsFirst = false,
    this.useFloatingCards = false,
  });

  final Widget canvasPane;
  final Widget controlsPane;
  final Widget? header;
  final double sidebarWidth;
  final Color canvasBackground;
  final bool controlsFirst;
  final bool useFloatingCards;

  @override
  Widget build(BuildContext context) {
    Widget buildStudioCard(Widget child, {Color color = Colors.white}) {
      return Container(
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(20.0),
          border: Border.all(color: const Color(0xFFE2E8F0)),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFF0F172A).withValues(alpha: 0.04),
              blurRadius: 16.0,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(20.0),
          child: child,
        ),
      );
    }

    if (useFloatingCards) {
      final controlsWidget = SizedBox(
        width: sidebarWidth,
        child: buildStudioCard(controlsPane),
      );
      final previewWidget = Expanded(
        child: buildStudioCard(
          Padding(
            padding: const EdgeInsets.all(18.0),
            child: canvasPane,
          ),
        ),
      );
      return Container(
        color: canvasBackground,
        child: Column(
          children: [
            ?header,
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(16.0),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: controlsFirst
                      ? [
                          controlsWidget,
                          const SizedBox(width: 16.0),
                          previewWidget,
                        ]
                      : [
                          previewWidget,
                          const SizedBox(width: 16.0),
                          controlsWidget,
                        ],
                ),
              ),
            ),
          ],
        ),
      );
    }

    final canvasSection = Expanded(
      child: Container(
        color: canvasBackground,
        padding: const EdgeInsets.all(24.0),
        child: Center(child: canvasPane),
      ),
    );
    final controlsSection = Container(
      width: sidebarWidth,
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border(
          left: controlsFirst
              ? BorderSide.none
              : const BorderSide(color: Color(0xFFE2E8F0)),
          right: controlsFirst
              ? const BorderSide(color: Color(0xFFE2E8F0))
              : BorderSide.none,
        ),
      ),
      child: controlsPane,
    );

    return Column(
      children: [
        ?header,
        Expanded(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: controlsFirst
                ? [controlsSection, canvasSection]
                : [canvasSection, controlsSection],
          ),
        ),
      ],
    );
  }
}

/// Shows a centered rounded [Dialog] on desktop viewports (>= 900px) and
/// falls back to [showModalBottomSheet] on mobile/tablet viewports.
Future<T?> showAdaptiveModalSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool isScrollControlled = true,
  bool useSafeArea = false,
  bool isDismissible = true,
  bool enableDrag = true,
  Color backgroundColor = Colors.white,
  ShapeBorder? mobileShape,
  double desktopMaxWidth = 560.0,
  double? desktopMaxHeight,
  double? desktopHeightFactor,
  EdgeInsets desktopInsetPadding = const EdgeInsets.symmetric(
    horizontal: 24.0,
    vertical: 24.0,
  ),
}) {
  if (isDesktopViewport(context)) {
    final screenHeight = MediaQuery.sizeOf(context).height;
    final resolvedMaxHeight =
        desktopMaxHeight ??
        (desktopHeightFactor != null
            ? screenHeight * desktopHeightFactor
            : screenHeight * 0.88);
    return showDialog<T>(
      context: context,
      barrierDismissible: isDismissible,
      builder: (dialogCtx) => Dialog(
        backgroundColor: backgroundColor,
        insetPadding: desktopInsetPadding,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24.0),
        ),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: desktopMaxWidth,
            maxHeight: resolvedMaxHeight,
          ),
          child: SizedBox(
            width: desktopMaxWidth,
            height: desktopHeightFactor != null ? resolvedMaxHeight : null,
            child: builder(dialogCtx),
          ),
        ),
      ),
    );
  }

  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: isScrollControlled,
    useSafeArea: useSafeArea,
    isDismissible: isDismissible,
    enableDrag: enableDrag,
    backgroundColor: backgroundColor,
    shape:
        mobileShape ??
        const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24.0)),
        ),
    builder: builder,
  );
}
