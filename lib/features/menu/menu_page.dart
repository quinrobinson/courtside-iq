// Menu — Phase 4.15a
//
// Measured from 294:1331:
//
//   header   ink 116: "Menu" ExtraBold 24 at 24/62
//   profile  avatar 52, name Bold 20, email Regular 14 muted, chevron
//   ACCOUNT  Subscription -> its plan
//   SUPPORT  Help Center, Send Feedback
//   ABOUT    Terms of Service, Privacy Policy
//   footer   version centred muted 13, then Log out centred SemiBold 17
//
// LOG OUT IS NOT DESTRUCTIVE-COLOURED. The frame draws it in ink, and that is
// right: signing out loses nothing, since everything lives on the server and
// comes back at the next sign-in. Painting it orange would rank it with
// Delete account, which cannot be undone.

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '/backend/local/backup_service.dart' as svc;
import '/backend/local/local_first_flag.dart';
import '/auth/supabase_auth/auth_util.dart';
import '/courtside_iq/design/ci_theme.dart';
import '/courtside_iq/design/components/ci_avatar.dart';
import '/courtside_iq/design/components/ci_confirm_dialog.dart';
import '/courtside_iq/design/components/ci_segmented_tabs.dart';
import '/courtside_iq/design/components/ci_settings_row.dart';
import '/courtside_iq/design/tokens/ci_colors.dart';
import '/courtside_iq/design/tokens/ci_metrics.dart';
import '/courtside_iq/design/tokens/ci_type.dart';
import '/courtside_iq/design/components/ci_toast.dart';
import '/features/home/entitlement_status.dart';
import '/courtside_iq/app_lock/app_lock_policy.dart';
import '/features/app_lock/app_lock_gate.dart' show AppLockActions;
import '/features/premium/entitlement_revision.dart';
import '/features/premium/lifetime_status.dart' show isIosPlatform;
import '/features/premium/paywall_repository.dart';
import '/backend/ondevice_ai/app_insight_engine.dart'
    show fullerInsightsOfferedHere;
import '/backend/ondevice_ai/fuller_insights_service.dart';
import '/courtside_iq/insights/fuller_insights.dart';
import '/features/insights/fuller_insights_flows.dart';
import '/features/premium/paywall_launcher.dart';
import 'account_repository.dart';
import 'backup_flows.dart';

/// "Courtside IQ · v2.0.0 (Build 250)", READ FROM THE BUNDLE.
///
/// Not a const kept in step with pubspec by hand. A version string is the one
/// piece of text a support conversation depends on being exactly right, and a
/// hand-maintained copy is the two-sources-of-truth shape this project has
/// been bitten by twice already.
Future<String> readVersionLabel() async {
  final info = await PackageInfo.fromPlatform();
  return 'Courtside IQ · v${info.version} (Build ${info.buildNumber})';
}

/// COURTSIDE IQ'S OWN TERMS, ON BOTH PLATFORMS.
///
/// v1 pointed iOS at Apple's standard EULA. Apple permits either theirs or
/// your own, and Google has no equivalent - so Apple's left a Play Store user
/// reading terms that did not govern their copy of the app.
///
/// One document we control covers both stores and can say things Apple's
/// boilerplate does not. Verified live 2026-07-23: the page is a real Terms &
/// Conditions document. Worth checking because the site is a Framer build
/// serving one <title> for every route, so a 200 proved nothing on its own -
/// /eula and /terms-of-service 404, which is what showed the routing
/// distinguishes real pages.
///
/// APPLE REQUIRES A CUSTOM EULA TO INCLUDE THEIR MINIMUM TERMS. That is a
/// condition on the page's CONTENT, not on this link, and it is worth
/// confirming before a 2.0 submission.
const String kTermsUrl = 'https://www.courtsideiq.app/terms';

const String kPrivacyUrl = 'https://www.courtsideiq.app/policy';

class MenuPage extends StatefulWidget {
  const MenuPage({
    super.key,
    this.entitlementReader = fetchEntitlementStatus,
    this.versionReader = readVersionLabel,
    this.repository = const AccountRepository(),
    this.onSignOut,
    this.onOpenProfile,
    this.onOpenHelp,
    this.onOpenFeedback,
    this.onOpenSubscription,
    this.localFirst,
    this.backupActions = const BackupActions(),
    this.restorePurchases = _restoreFromStore,
    this.lastBackupReader = svc.lastBackupAt,
    this.appLock = const AppLockActions(),
    this.isIos,
    this.fullerInsights,
    this.fullerInsightsOffered = fullerInsightsOfferedHere,
    this.openFullerInsightsPaywall,
  });

  /// The INSIGHTS row (Fuller insights PR 2, 1425:2093). Null means the app's
  /// one service; tests pass their own with a fake phone.
  final FullerInsightsService? fullerInsights;

  /// Whether this phone is offered the download: enough memory and no
  /// built-in model. Injectable so tests never ask the platform.
  final Future<bool> Function() fullerInsightsOffered;

  /// A Free parent's tap on the row: the Lifetime paywall on its insights
  /// slide (1432:2495). Null means the real paywall.
  final Future<void> Function(BuildContext context)? openFullerInsightsPaywall;

  /// The PRIVACY row's setting and the Face ID check (LF17 PR 5).
  /// Injectable so tests never reach SharedPreferences or the Face ID sheet.
  final AppLockActions appLock;

  /// Face ID or fingerprint wording. Null means decide by the platform.
  final bool? isIos;

  /// The YOUR DATA rows' actions and the "last saved" date (LF17 PR 3).
  /// Injectable so tests never touch a database or the share sheet.
  final BackupActions backupActions;

  /// "Restore purchases" (1390:6513): true when the account is premium
  /// afterwards. Injectable so tests never reach the store.
  final Future<bool> Function() restorePurchases;

  static Future<bool> _restoreFromStore() async =>
      await const PaywallRepository().restore() ==
      PurchaseOutcome.alreadyPremium;
  final Future<DateTime?> Function() lastBackupReader;

  /// The local-first Menu (1390:6513, LF17 PR 2): no account, so no profile
  /// row, no Log out, and Subscription becomes the PREMIUM group. Terms and
  /// Privacy move under the version line. Null means decide by the build.
  /// The YOUR DATA and PRIVACY groups arrive with backups (PR 3) and app lock
  /// (PR 5); Restore purchases with the lifetime paywall (PR 4).
  final bool? localFirst;

  final Future<EntitlementStatus> Function() entitlementReader;
  final Future<String> Function() versionReader;

  /// THE NAME IS NOT IN AUTH. currentUserDisplayName is permanently empty in
  /// this app, so reading it here showed "Your account" to everyone.
  final AccountRepository repository;

  final Future<void> Function()? onSignOut;
  final VoidCallback? onOpenProfile;
  final VoidCallback? onOpenHelp;
  final VoidCallback? onOpenFeedback;
  final VoidCallback? onOpenSubscription;

  @override
  State<MenuPage> createState() => _MenuPageState();
}

class _MenuPageState extends State<MenuPage> {
  EntitlementStatus? _entitlement;
  String _version = '';
  AccountProfile _profile = const AccountProfile();

  @override
  void initState() {
    super.initState();
    // A backup saved from Today's reminder, or opened, must update the date
    // here: the Menu tab stays alive, so initState alone reads it once.
    svc.backupRevision.addListener(_onBackupChanged);
    // The same for Premium: a purchase or restore made from the paywall (or
    // a renewal RevenueCat reports) must reach this row. Found on the iPhone
    // in LF16: a sandbox lifetime purchase left the row on "Expired" until
    // the app restarted.
    entitlementRevision.addListener(_loadEntitlement);
    _load();
    if (_localFirst) {
      _loadLock();
      _fuller.addListener(_onFullerChanged);
      _loadFullerOffered();
    }
  }

  FullerInsightsService get _fuller =>
      widget.fullerInsights ?? FullerInsightsService.instance;

  bool _fullerOffered = false;

  void _onFullerChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _loadFullerOffered() async {
    var offered = false;
    try {
      offered = await widget.fullerInsightsOffered();
    } catch (_) {}
    if (mounted) setState(() => _fullerOffered = offered);
  }

  Future<void> _tapFullerInsights() => runFullerInsightsRow(
    context,
    service: _fuller,
    premium: _entitlement == EntitlementStatus.premium,
    openPaywall: () async {
      final open = widget.openFullerInsightsPaywall;
      if (open != null) return open(context);
      if (await showPaywall(context, fullerInsights: true)) {
        entitlementRevision.value++;
      }
    },
  );

  bool get _localFirst => widget.localFirst ?? kLocalFirstBuild;

  bool get _ios => widget.isIos ?? isIosPlatform;

  bool _lockOn = false;

  /// True while turning the lock on waits for Face ID, so a second tap cannot
  /// open a second prompt.
  bool _lockBusy = false;

  Future<void> _loadLock() async {
    final on = await widget.appLock.isOn();
    if (mounted) setState(() => _lockOn = on);
  }

  /// Turning the lock ON asks for Face ID or a fingerprint once, so a parent
  /// never locks themselves out with a phone that cannot unlock. Turning it
  /// off needs nothing more: whoever is here is already in.
  Future<void> _setLock(bool on) async {
    setState(() => _lockBusy = true);
    try {
      if (on) {
        if (!await widget.appLock.canLock()) return;
        if (!await widget.appLock.unlock()) return;
      }
      await widget.appLock.setOn(on);
      if (mounted) setState(() => _lockOn = on);
    } finally {
      if (mounted) setState(() => _lockBusy = false);
    }
  }

  /// Null until read; "Never" before the first backup; then the date.
  DateTime? _lastBackup;
  bool _lastBackupRead = false;

  String? get _lastBackupLabel => !_lastBackupRead
      ? null
      : _lastBackup == null
      ? 'Never'
      : DateFormat('MMM d').format(_lastBackup!.toLocal());

  void _onBackupChanged() {
    if (_localFirst) _loadLastBackup();
  }

  @override
  void dispose() {
    svc.backupRevision.removeListener(_onBackupChanged);
    entitlementRevision.removeListener(_loadEntitlement);
    if (_localFirst) _fuller.removeListener(_onFullerChanged);
    super.dispose();
  }

  Future<void> _loadLastBackup() async {
    DateTime? at;
    try {
      at = await widget.lastBackupReader();
    } catch (_) {}
    if (mounted) {
      setState(() {
        _lastBackup = at;
        _lastBackupRead = true;
      });
    }
  }

  /// A restore that finds a purchase shows itself: the Premium row flips to
  /// "Premium" and every screen re-reads. Finding nothing says so, in the
  /// same words the paywall's Restore uses.
  Future<void> _restore() async {
    bool premium;
    try {
      premium = await widget.restorePurchases();
    } catch (_) {
      premium = false;
    }
    if (!mounted) return;
    if (premium) {
      setState(() => _entitlement = EntitlementStatus.premium);
      entitlementRevision.value++;
    } else {
      showCiToast(context, 'Nothing to restore on this account.',
          type: CiToastType.neutral);
    }
  }

  Future<void> _load() async {
    // Local-first has no account to read a name or email from.
    if (_localFirst) _loadLastBackup();
    if (!_localFirst) {
      final profile = await widget.repository.load();
      if (mounted) setState(() => _profile = profile);
    }

    await _loadEntitlement();
    try {
      final version = await widget.versionReader();
      if (mounted) setState(() => _version = version);
    } catch (_) {
      // A missing version line is a cosmetic loss. Failing the whole screen
      // over it would not be.
    }
  }

  Future<void> _loadEntitlement() async {
    final status = await widget.entitlementReader();
    if (mounted) setState(() => _entitlement = status);
  }

  /// The plan, or nothing until it is known.
  ///
  /// Blank rather than "Free" while loading: showing Free to a subscriber for
  /// half a second is the kind of thing that gets a support email.
  String? get _planLabel => switch (_entitlement) {
    null => null,
    EntitlementStatus.premium => 'Premium',
    EntitlementStatus.lapsed => 'Expired',
    EntitlementStatus.never => 'Free',
  };

  Future<void> _signOut() async {
    final confirmed = await showCiConfirmDialog(
      context,
      title: 'Log out?',
      message: "You'll need to sign back in to see your players.",
      confirmLabel: 'Log out',
      // Not destructive: everything is on the server and comes back at the
      // next sign-in. Matches 371:1901, the neutral confirm.
      destructive: false,
    );
    if (!confirmed) return;
    await widget.onSignOut?.call();
  }

  Future<void> _open(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null) return;
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  /// 1390:6513, in frame order.
  List<Widget> _localFirstRows(CiColors c) => [
    const _Header(),
    const CiSettingsGroupLabel(label: 'Premium'),
    CiSettingsRow(
      label: 'Premium',
      value: _planLabel,
      onTap: widget.onOpenSubscription,
    ),
    const CiHairline(),
    CiSettingsRow(label: 'Restore purchases', onTap: _restore),
    const CiHairline(),
    // Only on phones that can run it and have no built-in model, plus any
    // phone that already holds the download, so it can always be removed.
    // Hidden until the plan is known, so a subscriber never sees "Premium".
    if (_entitlement != null &&
        fullerInsightsRowVisible(
          offered: _fullerOffered,
          state: _fuller.state,
        )) ...[
      const CiSettingsGroupLabel(label: FullerInsightsCopy.groupLabel),
      CiSettingsRow(
        label: FullerInsightsCopy.rowLabel,
        value: fullerInsightsRowValue(
          premium: _entitlement == EntitlementStatus.premium,
          state: _fuller.state,
          progress: _fuller.progress,
        ),
        onTap: fullerInsightsRowAction(
                  premium: _entitlement == EntitlementStatus.premium,
                  state: _fuller.state,
                ) ==
                FullerInsightsRowAction.none
            ? null
            : _tapFullerInsights,
      ),
      const CiHairline(),
    ],
    const CiSettingsGroupLabel(label: 'Your data'),
    CiSettingsRow(
      label: 'Save a backup file',
      value: _lastBackupLabel,
      onTap: () async {
        final saved = await runSaveBackup(
          context,
          actions: widget.backupActions,
        );
        if (saved) _loadLastBackup();
      },
    ),
    const CiHairline(),
    CiSettingsRow(
      label: 'Open a backup file',
      onTap: () => runOpenBackup(context, actions: widget.backupActions),
    ),
    const CiHairline(),
    CiSettingsRow(
      label: 'Delete all data',
      onTap: () => runDeleteAllData(context, actions: widget.backupActions),
    ),
    const CiHairline(),
    const CiSettingsGroupLabel(label: 'Privacy'),
    CiSettingsToggleRow(
      label: AppLockCopy.row(ios: _ios),
      value: _lockOn,
      onChanged: _lockBusy ? null : _setLock,
    ),
    const CiHairline(),
    const CiSettingsGroupLabel(label: 'Support'),
    CiSettingsRow(label: 'Help Center', onTap: widget.onOpenHelp),
    const CiHairline(),
    CiSettingsRow(label: 'Send Feedback', onTap: widget.onOpenFeedback),
    const CiHairline(),
    const SizedBox(height: 22),
    if (_version.isNotEmpty) ...[
      Text(
        _version,
        textAlign: TextAlign.center,
        style: CiType.rowLabel.copyWith(color: c.textFaint),
      ),
      const SizedBox(height: 10),
    ],
    // Wrap, not Row: large text on a narrow phone puts the two links on two
    // lines instead of off the edge.
    Wrap(
      alignment: WrapAlignment.center,
      spacing: CiSpace.s5,
      children: [
        _FooterLink(label: 'Terms of Service', onTap: () => _open(kTermsUrl)),
        _FooterLink(label: 'Privacy Policy', onTap: () => _open(kPrivacyUrl)),
      ],
    ),
    const SizedBox(height: CiSpace.s8),
  ];

  @override
  Widget build(BuildContext context) {
    return CiSurface.light(
      child: Builder(
        builder: (context) {
          final c = CiColors.of(context);
          return Scaffold(
            backgroundColor: c.bg,
            body: ListView(
              padding: EdgeInsets.zero,
              children: _localFirst
                  ? _localFirstRows(c)
                  : [
                      const _Header(),
                      _ProfileRow(
                        profile: _profile,
                        onTap: widget.onOpenProfile,
                      ),
                      const CiHairline(),
                      const CiSettingsGroupLabel(label: 'Account'),
                      CiSettingsRow(
                        label: 'Subscription',
                        value: _planLabel,
                        onTap: widget.onOpenSubscription,
                      ),
                      const CiHairline(),
                      const CiSettingsGroupLabel(label: 'Support'),
                      CiSettingsRow(
                        label: 'Help Center',
                        onTap: widget.onOpenHelp,
                      ),
                      const CiHairline(),
                      CiSettingsRow(
                        label: 'Send Feedback',
                        onTap: widget.onOpenFeedback,
                      ),
                      const CiHairline(),
                      const CiSettingsGroupLabel(label: 'About'),
                      CiSettingsRow(
                        label: 'Terms of Service',
                        onTap: () => _open(kTermsUrl),
                      ),
                      const CiHairline(),
                      CiSettingsRow(
                        label: 'Privacy Policy',
                        onTap: () => _open(kPrivacyUrl),
                      ),
                      const CiHairline(),
                      const SizedBox(height: 22),
                      if (_version.isNotEmpty) ...[
                        Text(
                          _version,
                          textAlign: TextAlign.center,
                          style: CiType.rowLabel.copyWith(color: c.textFaint),
                        ),
                        const SizedBox(height: 10),
                      ],
                      Semantics(
                        button: true,
                        label: 'Log out',
                        container: true,
                        excludeSemantics: true,
                        child: InkWell(
                          onTap: _signOut,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              vertical: CiSpace.s3,
                            ),
                            child: Text(
                              'Log out',
                              textAlign: TextAlign.center,
                              style: CiType.rowTitle.copyWith(
                                color: c.text,
                                fontWeight: CiWeight.semiBold,
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: CiSpace.s8),
                    ],
            ),
            // Menu is a TAB, and it was the only one of the four with no nav
            // bar. Reaching it left a parent with no way to any other tab, so
            // it read as the bar "disappearing" - it was never there. The other
            // three set this; Menu was missed.
          );
        },
      ),
    );
  }
}

/// A small faint link under the version line (local-first Menu only).
class _FooterLink extends StatelessWidget {
  const _FooterLink({required this.label, required this.onTap});
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = CiColors.of(context);
    return Semantics(
      link: true,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: CiSpace.s2),
          child: Text(
            label,
            style: CiType.rowLabel.copyWith(color: c.textFaint),
          ),
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header();

  @override
  Widget build(BuildContext context) {
    return CiSurface.ink(
      statusBar: true,
      child: Builder(
        builder: (context) {
          final c = CiColors.of(context);
          return SafeArea(
            bottom: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                CiSpace.screen,
                CiSpace.s5,
                CiSpace.screen,
                CiSpace.s6,
              ),
              child: SizedBox(
                // Shared with the Players and Games headers, which sat 9pt
                // apart until this landed.
                height: kCiListHeaderContentHeight,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'Menu',
                    style: CiType.h2.copyWith(
                      color: c.text,
                      fontWeight: CiWeight.extraBold,
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// The account itself: avatar, name and email, opening Your Profile.
class _ProfileRow extends StatelessWidget {
  const _ProfileRow({required this.profile, this.onTap});

  final AccountProfile profile;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = CiColors.of(context);
    final email = profile.email;
    final name = profile.fullName;

    return Semantics(
      button: onTap != null,
      label: 'Your profile',
      container: true,
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            CiSpace.screen,
            CiSpace.s5,
            CiSpace.screen,
            CiSpace.s5,
          ),
          child: Row(
            children: [
              CiAvatar(
                // Falls back to the email so the initials are never blank -
                // an account can exist with no display name, and a bare grey
                // circle reads as a failed image load.
                name: name.isEmpty ? email : name,
                imageUrl: currentUserPhoto.isEmpty ? null : currentUserPhoto,
                size: 52,
              ),
              const SizedBox(width: CiSpace.s4),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      name.isEmpty ? 'Your account' : name,
                      style: CiType.h4.copyWith(
                        color: c.text,
                        fontWeight: CiWeight.bold,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (email.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        email,
                        style: CiType.bodySm.copyWith(color: c.textMuted),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: CiSpace.s2),
              Icon(Icons.chevron_right, size: 18, color: c.textMuted),
            ],
          ),
        ),
      ),
    );
  }
}
