// Lifetime switch — local-first LF17 (PR 4)
//
// Courtside IQ moves from subscriptions to one lifetime purchase (D5). Parents
// who ever paid get lifetime free (LF19 grants it in RevenueCat), and their old
// subscription has to stop renewing. This file answers, from RevenueCat alone,
// the three questions the approved frames need:
//
//   You're set for life   1390:6796 (iOS) / 1390:6844 (Android): show once?
//   Today cancel reminder 1393:6728 (iOS): show now?
//   Both: by when, and for how much, will the old plan renew?
//
// The decisions are pure functions on plain values so every case is tested
// without a store. The one reader at the bottom maps CustomerInfo onto them.
//
// ANDROID WAITS FOR THE TRUTH. Its frame says "We've cancelled your
// subscription". That is only true once Play Console has cancelled it (LF21),
// so the Android message is held back until RevenueCat reports the plan will
// not renew. iOS can't be cancelled by us at all, so iOS shows at once and
// asks the parent to do it.

import 'package:flutter/foundation.dart'
    show TargetPlatform, debugPrint, defaultTargetPlatform;
import 'package:purchases_flutter/purchases_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '/backend/local/phone_move.dart';
import '/features/home/entitlement_status.dart';

/// The lifetime price when the store can't be reached. The real one always
/// comes from the store, localised (frame 1390:6687 draws $24.99).
const String kFallbackLifetimePrice = r'$24.99';

/// An old subscription that will still charge the parent.
class RenewingPlan {
  const RenewingPlan({required this.productId, this.renewsAt, this.price});

  final String productId;

  /// When the store will charge again. Null if RevenueCat didn't say.
  final DateTime? renewsAt;

  /// Localised, e.g. "$5.99". Null if the store didn't return it.
  final String? price;
}

/// Everything the switch needs to know about one parent.
class LifetimeFacts {
  const LifetimeFacts({
    required this.premium,
    required this.everSubscribed,
    this.renewing,
  });

  /// Premium right now (lifetime, a grant, or a still-active subscription).
  final bool premium;

  /// Ever paid for a store subscription. Promotional grants don't count:
  /// they are what we give, not what a parent bought.
  final bool everSubscribed;

  /// The old plan that will still renew, if any.
  final RenewingPlan? renewing;

  static const none = LifetimeFacts(premium: false, everSubscribed: false);
}

/// "You're set for life", once, to a parent who subscribed and is premium.
/// Android only once the old plan is really cancelled (see the header).
bool shouldShowSetForLife(
  LifetimeFacts f, {
  required bool isIos,
  required bool alreadySeen,
}) {
  if (alreadySeen || !f.premium || !f.everSubscribed) return false;
  return isIos || f.renewing == null;
}

/// The Today reminder: iOS, while an old plan will still renew. It goes
/// away by itself once the store reports the parent cancelled.
bool shouldShowCancelReminder(LifetimeFacts f, {required bool isIos}) =>
    isIos && f.premium && f.renewing != null;

/// "Jan 12", or null when the store gave no date.
String? renewalDay(RenewingPlan p) {
  final d = p.renewsAt?.toLocal();
  if (d == null) return null;
  const months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  return '${months[d.month - 1]} ${d.day}';
}

/// The set-for-life callout line (1390:6796), with whatever the store told
/// us. Every version keeps "You keep everything either way."
String setForLifeCancelLine(RenewingPlan? p) {
  final day = p == null ? null : renewalDay(p);
  final price = p?.price;
  final by = day == null ? 'Cancel it' : 'Cancel by $day';
  final charge = price == null
      ? "or you'll be charged again"
      : "or you'll be charged $price again";
  return "Apple doesn't let us cancel it for you. $by $charge. "
      'You keep everything either way.';
}

/// The Today reminder's line (1393:6728).
String cancelReminderLine(RenewingPlan p) {
  final day = renewalDay(p);
  return day == null
      ? "Courtside IQ is yours for life. Cancel it so you aren't charged "
            'again.'
      : "Courtside IQ is yours for life. Cancel by $day so you aren't "
            'charged again.';
}

bool get isIosPlatform => defaultTargetPlatform == TargetPlatform.iOS;

// ── Dev override ────────────────────────────────────────────────────────────

/// DEV OVERRIDE. Null in every shipped build.
///
/// A past subscriber whose plan still renews can only come from a sandbox
/// purchase (LF18). To review the set-for-life screen and the reminder on a
/// phone before then, set this to e.g.
///   LifetimeFacts(premium: true, everSubscribed: true,
///       renewing: RenewingPlan(productId: 'monthly', price: r'$5.99',
///           renewsAt: DateTime(2027, 1, 12)))
/// run, review, and set it BACK TO NULL. A test fails if it is committed set,
/// exactly like kDebugForceEntitlement. Final, not const, so a date fits.
// ignore: prefer_const_declarations
final LifetimeFacts? kDebugForceLifetimeFacts = null;

// ── Reader ──────────────────────────────────────────────────────────────────

/// Reads the facts from RevenueCat. LifetimeFacts.none on any failure: the
/// safe default is to show nothing, never a wrong date or a false promise.
Future<LifetimeFacts> readLifetimeFacts() async {
  if (kDebugForceLifetimeFacts != null) return kDebugForceLifetimeFacts!;
  try {
    // ASK FOR A FRESH ANSWER. RevenueCat's SDK keeps its last customer for
    // up to five minutes, and logIn with the id it already has returns that
    // copy. Found in LF18 on the iPhone: after a sandbox cancel, RevenueCat
    // had recorded "won't renew" (our test webhook logged it), but coming
    // back to the app re-read the cached "will renew" and the Today banner
    // stayed. This read runs only at launch and on coming back to the app,
    // so the extra network call is rare.
    await Purchases.invalidateCustomerInfoCache();
    final uid = purchasesUserId;
    final info = uid.isEmpty
        ? await Purchases.getCustomerInfo()
        : (await Purchases.logIn(uid)).customerInfo;
    return await lifetimeFactsOf(info);
  } catch (e) {
    debugPrint('[lifetime] read failed: $e');
    return LifetimeFacts.none;
  }
}

/// Maps a customer onto the facts. The price lookup is the only extra call,
/// and only for a plan that will renew.
Future<LifetimeFacts> lifetimeFactsOf(CustomerInfo info) async {
  final bought = info.subscriptionsByProductIdentifier.values
      .where((s) => s.store != Store.promotional)
      .toList();

  SubscriptionInfo? next;
  for (final s in bought) {
    if (!s.isActive || !s.willRenew) continue;
    final at = DateTime.tryParse(s.expiresDate ?? '');
    final nextAt = DateTime.tryParse(next?.expiresDate ?? '');
    if (next == null ||
        (at != null && (nextAt == null || at.isAfter(nextAt)))) {
      next = s;
    }
  }

  RenewingPlan? renewing;
  if (next != null) {
    String? price;
    try {
      final products = await Purchases.getProducts([next.productIdentifier]);
      if (products.isNotEmpty) price = products.first.priceString;
    } catch (_) {}
    renewing = RenewingPlan(
      productId: next.productIdentifier,
      renewsAt: DateTime.tryParse(next.expiresDate ?? ''),
      price: price,
    );
  }

  return LifetimeFacts(
    premium: entitlementStatusOf(info) == EntitlementStatus.premium,
    everSubscribed: bought.isNotEmpty,
    renewing: renewing,
  );
}

// ── Seen once ───────────────────────────────────────────────────────────────

String _seenKey() => 'ciq_set_for_life_seen_$purchasesUserId';

Future<bool> setForLifeSeen() async =>
    (await SharedPreferences.getInstance()).getBool(_seenKey()) ?? false;

Future<void> markSetForLifeSeen() async =>
    (await SharedPreferences.getInstance()).setBool(_seenKey(), true);
