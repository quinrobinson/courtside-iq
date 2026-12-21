import 'dart:async';
import 'package:provider/provider.dart';
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_web_plugins/url_strategy.dart';

import 'auth/supabase_auth/supabase_user_provider.dart';
import 'auth/supabase_auth/auth_util.dart';

import 'package:path_provider/path_provider.dart';

import '/backend/local/dev_copy_down.dart';
import '/backend/local/local_first_flag.dart';
import '/backend/local/phone_move.dart';
import '/backend/ondevice_ai/bakeoff_runner.dart';
import '/backend/ondevice_ai/fuller_insights_service.dart';
import '/features/insights/fuller_insights_flows.dart' show FullerInsightsNotices;
import '/backend/supabase/supabase.dart';
import '/courtside_iq/local_store/local_photo_ref.dart';
import '/courtside_iq/game_sync/supabase_game_uploader.dart';
import '/features/app_lock/app_lock_gate.dart';
import '/features/auth/password_recovery_listener.dart';
import '/features/auth/signup_confirmation_listener.dart';
import '/features/games/games_revision.dart';
import '/features/dev/token_gallery_page.dart';
import 'flutter_flow/flutter_flow_util.dart';
import 'flutter_flow/internationalization.dart';
import 'flutter_flow/nav/nav.dart';
import 'flutter_flow/revenue_cat_util.dart' as revenue_cat;

/// App is a light-mode design: status bar must always show dark (black) icons.
/// FF-generated AppBars flip the overlay style based on their own background,
/// causing time/battery/signal icons to toggle. Setting this at startup and
/// wrapping MaterialApp with AnnotatedRegion pins it globally.
const _lightModeStatusBar = SystemUiOverlayStyle(
  statusBarColor: Colors.transparent,
  statusBarIconBrightness: Brightness.dark, // Android
  statusBarBrightness: Brightness.light,    // iOS
);

/// The LEAST time the splash (the Dot-burst C on ink) stays up: 3 s, Quin
/// 2026-09-28 (was 2.5 s). It is a floor, not a fixed time - the splash also
/// waits for the auth state to resolve, so a slow start holds it longer. The
/// clock starts when MyApp mounts, i.e. when the splash first paints; the
/// native launch screen before it (plain ink) does not count.
const Duration kSplashMinDuration = Duration(seconds: 3);

/// Dev-only: boot into the design-token gallery instead of the app.
/// Never commit this as true.
const bool kShowTokenGallery = false;

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  SystemChrome.setSystemUIOverlayStyle(_lightModeStatusBar);
  GoRouter.optionURLReflectsImperativeAPIs = true;
  usePathUrlStrategy();

  final environmentValues = FFDevEnvironmentValues();
  await environmentValues.initialize();

  await SupaFlow.initialize();
  // Local-first builds only: where player photos saved on the phone live. Read
  // at every launch because iOS can move the app's folder between versions.
  if (kLocalFirstBuild) {
    localPhotoRoot = (await getApplicationDocumentsDirectory()).path;
    // Developer only; does nothing in any other build. See the file.
    await maybeRunDevCopyDown();
    // Does this phone hold the parent's games yet (LF17)? Decides whether the
    // app reads the phone or stays on the server until the move finishes. Must
    // run before the sync queue below flushes anything.
    await loadPhoneMoveState();
    // Fuller insights: pick up a model download the app closing cut short.
    // Not awaited: it must never hold up launch.
    unawaited(FullerInsightsService.instance.init());
    // "Fuller insights are on" / "The download didn't finish", once, over
    // whatever screen the parent is on when a download ends (PR 2).
    FullerInsightsNotices(FullerInsightsService.instance, appNavigatorKey);
  }

  final appState = FFAppState(); // Initialize FFAppState
  await appState.initializePersistedState();

  // Phase 4.5: drain any game queued offline, and keep draining whenever
  // connectivity returns. Flushes once immediately so a game saved in a gym
  // last night syncs on launch rather than waiting for a connectivity change.
  gameSyncQueue.startAutoFlush();

  // Bridge the pure sync queue to the game-showing screens without the queue
  // importing the app layer: when the queue changes - a game synced on
  // reconnect drops the pending count - tell those screens to reload, so a
  // game that goes up minutes later appears on its own.
  gameSyncQueue.pendingCount.listen((_) => notifyGamesChanged());

  // Phase 4.9: a recovery email opens courtsideiq://reset-password. The
  // Supabase SDK establishes the session; this routes to the reset screen.
  // Started before runApp so a COLD start from the email link is caught.
  PasswordRecoveryListener.instance.start();

  // Phase 4.18: a signup confirmation email opens courtsideiq://login-callback.
  // The SDK would sign the parent straight in; this instead lands them on the
  // sign-in screen (consistent with confirming on another device) with a
  // success toast. Started before runApp so a COLD start from the link is
  // caught.
  SignupConfirmationListener.instance.start();

  await revenue_cat.initialize(
    "appl_qUqQLfzwGyGbActDYFmZwkLAcsP",
    "goog_spQjbEAFjEqPtbbDzXlBbaypJCn",
    debugLogEnabled: false,
    loadDataAfterLaunch: true,
  );

  // Phase 4.7 dev switch: boot straight into the design-token gallery to
  // review tokens visually. MUST be false for any real build - it replaces
  // the entire app. Delete this block once 4B is signed off.
  if (kShowTokenGallery) {
    runApp(MaterialApp(
      debugShowCheckedModeBanner: false,
      home: const TokenGalleryPage(),
    ));
    return;
  }

  runApp(MultiProvider(
    providers: [
      ChangeNotifierProvider(
        create: (context) => appState,
      ),
    ],
    child: MyApp(),
  ));

  // Local-first LF4, developer only: run the on-device AI test cases in the
  // background and print the results for scripts/bakeoff/score.py.
  if (kDebugMode && kOnDeviceBakeoff) {
    runOnDeviceBakeoff();
  }
}

class MyApp extends StatefulWidget {
  // This widget is the root of your application.
  @override
  State<MyApp> createState() => _MyAppState();

  static _MyAppState of(BuildContext context) =>
      context.findAncestorStateOfType<_MyAppState>()!;
}

class MyAppScrollBehavior extends MaterialScrollBehavior {
  @override
  Set<PointerDeviceKind> get dragDevices => {
        PointerDeviceKind.touch,
        PointerDeviceKind.mouse,
      };
}

class _MyAppState extends State<MyApp> {
  Locale? _locale;

  late AppStateNotifier _appStateNotifier;
  late GoRouter _router;
  String getRoute([RouteMatch? routeMatch]) {
    final RouteMatch lastMatch =
        routeMatch ?? _router.routerDelegate.currentConfiguration.last;
    final RouteMatchList matchList = lastMatch is ImperativeRouteMatch
        ? lastMatch.matches
        : _router.routerDelegate.currentConfiguration;
    return matchList.uri.toString();
  }

  List<String> getRouteStack() =>
      _router.routerDelegate.currentConfiguration.matches
          .map((e) => getRoute(e))
          .toList();
  late Stream<BaseAuthUser> userStream;

  @override
  void initState() {
    super.initState();

    _appStateNotifier = AppStateNotifier.instance;
    _router = createRouter(_appStateNotifier);
    userStream = courtsideIQSupabaseUserStream()
      ..listen((user) {
        _appStateNotifier.update(user);
      });
    jwtTokenStream.listen((_) {});
    Future.delayed(
      kSplashMinDuration,
      () => _appStateNotifier.stopShowingSplashImage(),
    );
  }

  void setLocale(String language) {
    safeSetState(() => _locale = createLocale(language));
  }

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: _lightModeStatusBar,
      child: MaterialApp.router(
      debugShowCheckedModeBanner: false,
      title: 'Courtside IQ',
      scrollBehavior: MyAppScrollBehavior(),
      localizationsDelegates: [
        FFLocalizationsDelegate(),
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        FallbackMaterialLocalizationDelegate(),
        FallbackCupertinoLocalizationDelegate(),
      ],
      locale: _locale,
      supportedLocales: const [
        Locale('en'),
      ],
      theme: ThemeData(
        brightness: Brightness.light,
        // Pin dark status-bar icons for every AppBar in the app.
        // FF-generated AppBars override the AnnotatedRegion approach, so this
        // ThemeData default is the only reliable place to set it globally.
        appBarTheme: const AppBarTheme(
          systemOverlayStyle: SystemUiOverlayStyle(
            statusBarColor: Colors.transparent,
            statusBarIconBrightness: Brightness.dark, // Android
            statusBarBrightness: Brightness.light,    // iOS
          ),
        ),
        scrollbarTheme: ScrollbarThemeData(
          thumbVisibility: WidgetStateProperty.all(false),
        ),
      ),
      routerConfig: _router,
      // LF17 PR 5: App lock covers every route, sheet and dialog from here.
      // Local-first builds only; the store app has accounts instead.
      builder: kLocalFirstBuild
          ? (context, child) => AppLockGate(child: child ?? const SizedBox())
          : null,
      ),
    );
  }
}
