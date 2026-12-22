import 'package:flutter/material.dart';
import 'package:panchayat_post/core/routes/app_routes.dart';
import 'package:panchayat_post/core/widgets/panchayat_bottom_nav.dart';
import 'package:panchayat_post/features/subscription/data/subscription_service.dart';
import 'package:panchayat_post/features/subscription/domain/models/account_status.dart';

/// Compact VIP / Lock badge displayed on restricted templates or cards when `isLocked == true`.
class VipLockBadge extends StatelessWidget {
  const VipLockBadge({super.key, this.compact = false});

  final bool compact;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 6 : 8,
        vertical: compact ? 3 : 4,
      ),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFFF59E0B), Color(0xFFD97706)],
        ),
        borderRadius: BorderRadius.circular(999),
        boxShadow: const [
          BoxShadow(
            color: Color(0x33000000),
            blurRadius: 4,
            offset: Offset(0, 1),
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.lock_rounded,
            size: compact ? 11 : 12,
            color: Colors.white,
          ),
          const SizedBox(width: 3),
          Text(
            'VIP',
            style: TextStyle(
              color: Colors.white,
              fontSize: compact ? 9.5 : 10.5,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.4,
            ),
          ),
        ],
      ),
    );
  }
}

/// Reactive plan & remaining downloads pill for Editor / Profile headers.
class AccountPlanChip extends StatelessWidget {
  const AccountPlanChip({super.key, this.onTap, this.compact = false});

  final VoidCallback? onTap;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<AccountStatus?>(
      valueListenable: SubscriptionService.instance.statusNotifier,
      builder: (context, status, _) {
        if (status == null) return const SizedBox.shrink();
        final isVip = status.hasActivePlan;
        final isBlocked = status.isExhaustedOrBlocked;
        final bg = isBlocked
            ? const Color(0xFFFEE2E2)
            : (isVip ? const Color(0xFFFEF3C7) : const Color(0xFFEEE8FA));
        final fg = isBlocked
            ? const Color(0xFFB91C1C)
            : (isVip ? const Color(0xFFB45309) : const Color(0xFF6D28D9));

        final String creditText;
        if (isBlocked) {
          creditText = status.hasActivePlan ? '0 left' : '0 left - Upgrade';
        } else if (status.isUnlimited) {
          creditText = compact ? '∞' : 'Unlimited';
        } else {
          creditText = '${status.remainingCredits}/${status.totalCredits} left';
        }
        final text = '${status.planName}: $creditText';

        return Material(
          color: bg,
          borderRadius: BorderRadius.circular(999),
          child: InkWell(
            borderRadius: BorderRadius.circular(999),
            onTap:
                onTap ??
                () => Navigator.of(context).pushNamed(AppRoutes.subscription),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    isVip
                        ? Icons.workspace_premium_rounded
                        : Icons.bolt_rounded,
                    size: 14,
                    color: fg,
                  ),
                  const SizedBox(width: 4),
                  Flexible(
                    child: Text(
                      text,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      softWrap: false,
                      style: TextStyle(
                        color: fg,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Inline Plan / Credits Exhausted Paywall card shown when `accountStatus.blocked == true`.
class CreditsExhaustedPaywall extends StatelessWidget {
  const CreditsExhaustedPaywall({super.key, this.status, this.onRefresh});

  final AccountStatus? status;
  final VoidCallback? onRefresh;

  @override
  Widget build(BuildContext context) {
    final st = status ?? SubscriptionService.instance.currentStatus;
    final usedText = st != null && !st.isUnlimited
        ? '${st.usedCredits}/${st.totalCredits} posts used'
        : '0 credits left';
    final planStatus = (st?.planStatus ?? 'exhausted').toUpperCase();

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFFFECACA), width: 1.5),
        boxShadow: const [
          BoxShadow(
            color: Color(0x14000000),
            blurRadius: 12,
            offset: Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.all(14),
            decoration: const BoxDecoration(
              color: Color(0xFFFEF2F2),
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.lock_clock_rounded,
              color: Color(0xFFDC2626),
              size: 34,
            ),
          ),
          const SizedBox(height: 12),
          Text(
            st?.planStatus == 'expired'
                ? 'Plan Expired'
                : 'Post Credits Exhausted',
            style: const TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w900,
              color: Color(0xFF1E293B),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Status: $planStatus • $usedText',
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: Color(0xFFB91C1C),
            ),
          ),
          const SizedBox(height: 8),
          const Text(
            'Upgrade your plan to unlock poster creation, frames, and downloads.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13, color: Color(0xFF64748B)),
          ),
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF7654C8),
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 13),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              onPressed: () async {
                await Navigator.of(context).pushNamed(AppRoutes.subscription);
                onRefresh?.call();
              },
              icon: const Icon(Icons.bolt_rounded),
              label: const Text(
                'Buy Plan / Upgrade',
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
              ),
            ),
          ),
          const SizedBox(height: 8),
          TextButton.icon(
            onPressed: () =>
                openWhatsAppSupport(uniqueId: st?.uniqueId, context: context),
            icon: const Icon(
              Icons.chat_rounded,
              color: Color(0xFF16A34A),
              size: 18,
            ),
            label: const Text(
              'Need Help? Chat on WhatsApp',
              style: TextStyle(
                color: Color(0xFF16A34A),
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Export watermark overlay (disabled so downloaded/exported posters stay clean).
class AppWatermarkOverlay extends StatelessWidget {
  const AppWatermarkOverlay({super.key});

  @override
  Widget build(BuildContext context) {
    return const SizedBox.shrink();
  }
}
