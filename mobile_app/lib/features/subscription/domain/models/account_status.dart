/// Models for account subscription status, download limits, plans, and payment settings.
class AccountStatus {
  const AccountStatus({
    this.isSubscribed = false,
    this.isUnlimitedPremium = false,
    this.isFreeTrial = false,
    this.planStatus = 'free',
    this.planType = 'free',
    this.planName = 'Free',
    this.subscriptionEndDate,
    this.dailyDownloadLimit = 3,
    this.todayDownloadCount = 0,
    this.remainingDownloads = 3,
    this.unlimitedDownloads = false,
    this.unlimitedCredits = false,
    this.totalCredits = 3,
    this.usedCredits = 0,
    this.remainingCredits = 3,
    this.freeCreditsTotal = 3,
    this.freeCreditsUsed = 0,
    this.freeCreditsRemaining = 3,
    this.freeTierExhausted = false,
    this.paidCreditsTotal = 0,
    this.paidCreditsUsed = 0,
    this.paidCreditsRemaining = 0,
    this.blocked = false,
    this.blockReason,
    this.canAccessRestricted = false,
    this.maxBusinesses = 1,
    this.watermarkEnabled = true,
    this.uniqueId,
  });

  final bool isSubscribed;
  final bool isUnlimitedPremium;
  final bool isFreeTrial;

  /// 'free' | 'active' | 'exhausted' | 'expired'
  final String planStatus;

  /// 'free' | 'paid' | 'trial'
  final String planType;
  final String planName;
  final DateTime? subscriptionEndDate;
  final int dailyDownloadLimit;
  final int todayDownloadCount;
  final int remainingDownloads;
  final bool unlimitedDownloads;
  final bool unlimitedCredits;

  final int totalCredits;
  final int usedCredits;
  final int remainingCredits;
  final int freeCreditsTotal;
  final int freeCreditsUsed;
  final int freeCreditsRemaining;
  final bool freeTierExhausted;
  final int paidCreditsTotal;
  final int paidCreditsUsed;
  final int paidCreditsRemaining;
  final bool blocked;
  final String? blockReason;

  final bool canAccessRestricted;
  final int maxBusinesses;
  final bool watermarkEnabled;
  final String? uniqueId;

  bool get isUnlimited =>
      unlimitedCredits ||
      unlimitedDownloads ||
      totalCredits < 0 ||
      remainingCredits < 0 ||
      (isSubscribed && dailyDownloadLimit <= 0 && !blocked);

  bool get hasActivePlan =>
      isSubscribed || isUnlimitedPremium || planStatus == 'active';

  bool get isExhaustedOrBlocked =>
      blocked ||
      (planStatus == 'expired' && !isUnlimited) ||
      (!isUnlimited && (planStatus == 'exhausted' || remainingCredits <= 0));

  String get dailyLimitLabel => (isUnlimited || dailyDownloadLimit <= 0)
      ? 'Unlimited'
      : '$dailyDownloadLimit/day';

  String get remainingLabel {
    if (hasActivePlan && isUnlimited) {
      return 'Unlimited';
    }
    if (isExhaustedOrBlocked) {
      return hasActivePlan ? '0 left' : '0 left - Upgrade';
    }
    if (isUnlimited) {
      return 'Unlimited';
    }
    return '$remainingCredits/$totalCredits left';
  }

  factory AccountStatus.fromJson(Map<String, dynamic> json) {
    final rawEnd = json['subscriptionEndDate']?.toString();
    final endDate = rawEnd != null && rawEnd.isNotEmpty
        ? DateTime.tryParse(rawEnd)
        : null;
    final limit = (json['dailyDownloadLimit'] as num?)?.toInt() ?? 3;
    final today = (json['todayDownloadCount'] as num?)?.toInt() ?? 0;

    final rawPlanStatus = (json['planStatus'] ?? '')
        .toString()
        .trim()
        .toLowerCase();
    final isUnlimitedPremium = json['isUnlimitedPremium'] == true;
    final isSub =
        json['isSubscribed'] == true ||
        isUnlimitedPremium ||
        rawPlanStatus == 'active';
    final rawTotalCreds = (json['totalCredits'] as num?)?.toInt();
    final rawRemainingCreds = (json['remainingCredits'] as num?)?.toInt();
    final totalCreds = rawTotalCreds ?? limit;
    final unlimitedCredsFlag =
        json['unlimitedCredits'] == true ||
        (rawTotalCreds != null && rawTotalCreds < 0) ||
        (rawRemainingCreds != null && rawRemainingCreds < 0);
    final unlimitedDlsFlag =
        json['unlimitedDownloads'] == true ||
        (isSub && limit <= 0) ||
        (json['totalCredits'] == null && limit <= 0);
    final unlimited = unlimitedCredsFlag || unlimitedDlsFlag;

    final usedCreds = (json['usedCredits'] as num?)?.toInt() ?? today;
    final remainingCreds = unlimited
        ? -1
        : (rawRemainingCreds ??
              (json['remainingDownloads'] as num?)?.toInt() ??
              (totalCreds - usedCreds).clamp(0, totalCreds));

    final remainingDls = unlimited
        ? -1
        : ((json['remainingDownloads'] as num?)?.toInt() ?? remainingCreds);

    final rawPlanType = (json['planType'] ?? '')
        .toString()
        .trim()
        .toLowerCase();

    final blocked = json['blocked'] == false
        ? false
        : (json['blocked'] == true ||
              rawPlanStatus == 'exhausted' ||
              rawPlanStatus == 'expired' ||
              (!unlimited && remainingCreds <= 0));

    final watermark = json.containsKey('watermarkEnabled')
        ? json['watermarkEnabled'] == true
        : !(isSub && unlimited && !blocked);

    return AccountStatus(
      isSubscribed: isSub,
      isUnlimitedPremium: isUnlimitedPremium,
      isFreeTrial: json['isFreeTrial'] == true,
      planStatus: rawPlanStatus.isNotEmpty
          ? rawPlanStatus
          : (blocked ? 'exhausted' : (isSub ? 'active' : 'free')),
      planType: rawPlanType.isNotEmpty
          ? rawPlanType
          : (isSub ? 'paid' : 'free'),
      planName: (json['planName']?.toString().trim().isNotEmpty ?? false)
          ? json['planName'].toString().trim()
          : 'Free',
      subscriptionEndDate: endDate,
      dailyDownloadLimit: limit,
      todayDownloadCount: today,
      remainingDownloads: remainingDls,
      unlimitedDownloads: unlimitedDlsFlag || unlimited,
      unlimitedCredits: unlimitedCredsFlag || unlimited,
      totalCredits: unlimited ? -1 : totalCreds,
      usedCredits: usedCreds,
      remainingCredits: remainingCreds,
      freeCreditsTotal: (json['freeCreditsTotal'] as num?)?.toInt() ?? 3,
      freeCreditsUsed: (json['freeCreditsUsed'] as num?)?.toInt() ?? 0,
      freeCreditsRemaining:
          (json['freeCreditsRemaining'] as num?)?.toInt() ?? 0,
      freeTierExhausted: json['freeTierExhausted'] == true,
      paidCreditsTotal: (json['paidCreditsTotal'] as num?)?.toInt() ?? 0,
      paidCreditsUsed: (json['paidCreditsUsed'] as num?)?.toInt() ?? 0,
      paidCreditsRemaining:
          (json['paidCreditsRemaining'] as num?)?.toInt() ?? 0,
      blocked: blocked,
      blockReason: json['blockReason']?.toString(),
      canAccessRestricted: json['canAccessRestricted'] == true,
      maxBusinesses: (json['maxBusinesses'] as num?)?.toInt() ?? 1,
      watermarkEnabled: watermark,
      uniqueId: json['uniqueId']?.toString(),
    );
  }

  Map<String, dynamic> toJson() => {
    'isSubscribed': isSubscribed,
    'isUnlimitedPremium': isUnlimitedPremium,
    'isFreeTrial': isFreeTrial,
    'planStatus': planStatus,
    'planType': planType,
    'planName': planName,
    'subscriptionEndDate': subscriptionEndDate?.toIso8601String(),
    'dailyDownloadLimit': dailyDownloadLimit,
    'todayDownloadCount': todayDownloadCount,
    'remainingDownloads': remainingDownloads,
    'unlimitedDownloads': unlimitedDownloads,
    'unlimitedCredits': unlimitedCredits,
    'totalCredits': totalCredits,
    'usedCredits': usedCredits,
    'remainingCredits': remainingCredits,
    'freeCreditsTotal': freeCreditsTotal,
    'freeCreditsUsed': freeCreditsUsed,
    'freeCreditsRemaining': freeCreditsRemaining,
    'freeTierExhausted': freeTierExhausted,
    'paidCreditsTotal': paidCreditsTotal,
    'paidCreditsUsed': paidCreditsUsed,
    'paidCreditsRemaining': paidCreditsRemaining,
    'blocked': blocked,
    'blockReason': blockReason,
    'canAccessRestricted': canAccessRestricted,
    'maxBusinesses': maxBusinesses,
    'watermarkEnabled': watermarkEnabled,
    'uniqueId': uniqueId,
  };
}

class SubscriptionPlan {
  const SubscriptionPlan({
    required this.id,
    required this.subscriptionName,
    required this.subscriptionAmount,
    required this.subscriptionDuration,
    required this.dailyDownloadLimit,
    this.postCredits = -1,
    this.description = '',
    this.features = const [],
    this.isPopular = false,
    this.subscriptionType = 'panchayat',
  });

  final String id;
  final String subscriptionName;
  final num subscriptionAmount;
  final int subscriptionDuration;
  final int dailyDownloadLimit;

  /// Total post credits included (-1 for unlimited)
  final int postCredits;
  final String description;
  final List<String> features;
  final bool isPopular;
  final String subscriptionType;

  String get creditsLabel =>
      postCredits < 0 ? 'Unlimited Posts' : '$postCredits Posts';

  String get dailyLimitLabel =>
      dailyDownloadLimit <= 0 ? 'Unlimited' : '$dailyDownloadLimit/day';

  factory SubscriptionPlan.fromJson(Map<String, dynamic> json) {
    final rawFeatures = json['features'];
    final features = <String>[];
    if (rawFeatures is List) {
      for (final f in rawFeatures) {
        final str = f?.toString().trim() ?? '';
        if (str.isNotEmpty) features.add(str);
      }
    } else if (rawFeatures is String && rawFeatures.trim().isNotEmpty) {
      features.addAll(
        rawFeatures
            .split(RegExp(r'[\n,]'))
            .map((e) => e.trim())
            .where((e) => e.isNotEmpty),
      );
    }

    final dailyLimit = (json['dailyDownloadLimit'] as num?)?.toInt() ?? 50;
    final rawCredits =
        (json['postCredits'] as num?)?.toInt() ??
        (json['totalCredits'] as num?)?.toInt() ??
        (json['credits'] as num?)?.toInt();
    final credits = rawCredits ?? (dailyLimit <= 0 ? -1 : dailyLimit);

    return SubscriptionPlan(
      id: (json['_id'] ?? json['id'] ?? '').toString(),
      subscriptionName:
          (json['subscriptionName'] ?? json['name'] ?? 'Premium Plan')
              .toString()
              .trim(),
      subscriptionAmount: (json['subscriptionAmount'] as num?) ?? 0,
      subscriptionDuration:
          (json['subscriptionDuration'] as num?)?.toInt() ?? 1,
      dailyDownloadLimit: dailyLimit,
      postCredits: credits,
      description: (json['description'] ?? '').toString().trim(),
      features: features,
      isPopular: json['isPopular'] == true || json['isPopular'] == 'true',
      subscriptionType: (json['subscriptionType'] ?? 'panchayat')
          .toString()
          .trim(),
    );
  }
}

class PaymentSettings {
  const PaymentSettings({
    this.enabled = true,
    this.provider = 'razorpay',
    this.currency = 'INR',
    this.upiId = '',
    this.upiName = 'PanchayatPost',
    this.paymentNote = 'Pay securely to unlock restricted VIP posts and higher download limits.',
    this.razorpayKeyId = '',
  });

  final bool enabled;
  final String provider;
  final String currency;
  final String upiId;
  final String upiName;
  final String paymentNote;
  final String razorpayKeyId;

  bool get supportsRazorpay =>
      enabled && (provider == 'razorpay' || provider == 'both');

  bool get supportsUpiManual =>
      enabled && (provider == 'upi_manual' || provider == 'both');

  factory PaymentSettings.fromJson(Map<String, dynamic> json) {
    return PaymentSettings(
      enabled: json['enabled'] != false,
      provider: (json['provider'] ?? 'razorpay').toString().trim(),
      currency: (json['currency'] ?? 'INR').toString().trim(),
      upiId: (json['upiId'] ?? '').toString().trim(),
      upiName: (json['upiName'] ?? 'PanchayatPost').toString().trim(),
      paymentNote:
          (json['paymentNote'] ??
                  'Pay securely to unlock restricted VIP posts and higher download limits.')
              .toString()
              .trim(),
      razorpayKeyId: (json['razorpayKeyId'] ?? '').toString().trim(),
    );
  }
}

class DownloadVerifyResult {
  const DownloadVerifyResult({
    required this.allowed,
    this.code,
    this.message,
    this.accountStatus,
  });

  final bool allowed;
  final String? code;
  final String? message;
  final AccountStatus? accountStatus;
}

class RazorpayOrderInfo {
  const RazorpayOrderInfo({
    required this.orderId,
    required this.keyId,
    required this.amount,
    required this.currency,
  });

  final String orderId;
  final String keyId;
  final int amount;
  final String currency;
}

class SubscriptionOverview {
  const SubscriptionOverview({
    required this.plans,
    required this.paymentSettings,
    this.accountStatus,
    this.history = const [],
  });

  final List<SubscriptionPlan> plans;
  final PaymentSettings paymentSettings;
  final AccountStatus? accountStatus;
  final List<Map<String, dynamic>> history;
}
