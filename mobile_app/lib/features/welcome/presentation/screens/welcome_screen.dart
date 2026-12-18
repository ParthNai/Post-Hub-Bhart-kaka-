import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:panchayat_post/core/constants/app_colors.dart';
import 'package:panchayat_post/core/widgets/responsive_layout.dart';
import '../widgets/welcome_action_buttons.dart';
import '../widgets/welcome_background_painter.dart';
import '../widgets/welcome_content_widget.dart';
import '../widgets/welcome_header_widget.dart';
import '../widgets/welcome_hero_widget.dart';
import '../widgets/welcome_legal_footer.dart';

/// Screen 02: Welcome Screen for Panchayat Post.
/// Reproduces the approved Screen 02 UI reference image with exact visual fidelity:
/// - Screen-filling background with top decorative corner waves and bottom village silhouette
/// - Header with official logo + stacked title and interactive language selector badge
/// - Poster-preview hero section featuring the 5 fanned-out celebration cards with smooth entrance animation
/// - Localized heading ("તમારા ગામની દરેક વાત, હવે સુંદર પોસ્ટ સાથે!") and subtitle
/// - Primary button: "ચાલો શરૂ કરીએ →"
/// - Secondary button: "👤 પહેલેથી એકાઉન્ટ છે? Login"
/// - Working Privacy Policy and Terms & Conditions legal footer links
class WelcomeScreen extends StatelessWidget {
  const WelcomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarColor: Colors.black,
        statusBarIconBrightness: Brightness.light,
        statusBarBrightness: Brightness.dark,
        systemNavigationBarColor: Colors.transparent,
        systemNavigationBarIconBrightness: Brightness.dark,
      ),
      child: Scaffold(
        backgroundColor: AppColors.background,
        body: isDesktopViewport(context)
            ? _buildDesktopLayout(context)
            : _buildMobileLayout(context),
      ),
    );
  }

  Widget _buildDesktopLayout(BuildContext context) {
    return DesktopCenteredCardShell(
      maxWidth: 640.0,
      header: const Padding(
        padding: EdgeInsets.symmetric(vertical: 6.0),
        child: WelcomeHeaderWidget(),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 28.0, horizontal: 36.0),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const WelcomeHeroWidget(height: 270.0),
            const SizedBox(height: 16.0),
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: 14.0,
                vertical: 6.0,
              ),
              decoration: BoxDecoration(
                color: const Color(0xFFFFF7ED),
                borderRadius: BorderRadius.circular(24.0),
                border: Border.all(color: const Color(0xFFFED7AA)),
              ),
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.auto_awesome,
                    size: 15.0,
                    color: AppColors.accentOrange,
                  ),
                  SizedBox(width: 6.0),
                  Flexible(
                    child: Text(
                      'Panchayat & Community Poster Studio',
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textNavy,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16.0),
            const WelcomeContentWidget(),
            const SizedBox(height: 22.0),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420.0),
              child: WelcomeActionButtons(),
            ),
            const SizedBox(height: 18.0),
            const WelcomeLegalFooter(),
          ],
        ),
      ),
    );
  }

  Widget _buildMobileLayout(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        // 1. Top decorative corner waves painter
        const Positioned(
          top: 0,
          left: 0,
          right: 0,
          height: 180,
          child: RepaintBoundary(
            child: CustomPaint(
              isComplex: true,
              willChange: false,
              painter: WelcomeBackgroundPainter(),
            ),
          ),
        ),

        // 2. Foreground scrollable content respecting safe areas
        SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final heroHeight =
                  (constraints.maxHeight * 0.28).clamp(170.0, 255.0);

              return SingleChildScrollView(
                physics: const ClampingScrollPhysics(),
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    minHeight: constraints.maxHeight,
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const WelcomeHeaderWidget(),
                          const SizedBox(height: 6.0),
                          WelcomeHeroWidget(height: heroHeight),
                          const SizedBox(height: 12.0),
                          const WelcomeContentWidget(),
                        ],
                      ),
                      const Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SizedBox(height: 16.0),
                          WelcomeActionButtons(),
                          SizedBox(height: 14.0),
                          WelcomeLegalFooter(),
                          SizedBox(height: 6.0),
                        ],
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}
