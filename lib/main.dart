import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:home_widget/home_widget.dart';

import 'auth/welcome_screen.dart';
import 'firebase_options.dart';
import 'screen/home_screen.dart';
import 'services/category_service.dart';
import 'services/checklist_service.dart';
import 'services/database_service.dart';
import 'services/reminder_service.dart';
import 'services/template_service.dart';
import 'services/widget_data_service.dart';
import 'theme/app_theme.dart';

final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  try {
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );
  } catch (error, stackTrace) {
    debugPrint('Firebase initialization failed: $error');
    debugPrintStack(stackTrace: stackTrace);
  }

  try {
    await DatabaseService.instance.init();
  } catch (error, stackTrace) {
    debugPrint('Database initialization failed: $error');
    debugPrintStack(stackTrace: stackTrace);
  }

  try {
    await ReminderService.instance.init();
  } catch (error, stackTrace) {
    debugPrint('Reminder initialization failed: $error');
    debugPrintStack(stackTrace: stackTrace);
  }

  _registerWidgetRefreshHooks();
  unawaited(WidgetDataService.instance.cacheWidgetData());

  final initialWidgetUri = await _readInitialWidgetLaunch();
  final openTomorrowOnLaunch = _isTomorrowWidgetUri(initialWidgetUri);

  runApp(DalaNaApp(openTomorrowOnLaunch: openTomorrowOnLaunch));
}

void _registerWidgetRefreshHooks() {
  Future<void> refresh() => WidgetDataService.instance.cacheWidgetData();
  ChecklistService.instance.setMutationListener(refresh);
  TemplateService.instance.setMutationListener(refresh);
  CategoryService.instance.setMutationListener(refresh);
  ReminderService.instance.onSettingsChanged = refresh;
}

Future<Uri?> _readInitialWidgetLaunch() async {
  try {
    return await HomeWidget.initiallyLaunchedFromHomeWidget();
  } catch (error, stackTrace) {
    debugPrint('Widget launch read failed: $error');
    debugPrintStack(stackTrace: stackTrace);
    return null;
  }
}

bool _isTomorrowWidgetUri(Uri? uri) {
  if (uri == null) return false;
  if (uri.scheme != 'dalana' || uri.host != 'widget') return false;
  return uri.pathSegments.contains('tomorrow');
}

@visibleForTesting
bool isTomorrowWidgetUri(Uri? uri) => _isTomorrowWidgetUri(uri);

class DalaNaApp extends StatefulWidget {
  const DalaNaApp({super.key, this.openTomorrowOnLaunch = false});

  final bool openTomorrowOnLaunch;

  @override
  State<DalaNaApp> createState() => _DalaNaAppState();
}

class _DalaNaAppState extends State<DalaNaApp> with WidgetsBindingObserver {
  StreamSubscription<Uri?>? _widgetClickSub;
  DateTime? _lastLifecycleRefresh;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _listenForWidgetClicks();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _widgetClickSub?.cancel();
    super.dispose();
  }

  void _listenForWidgetClicks() {
    try {
      _widgetClickSub = HomeWidget.widgetClicked.listen((uri) {
        if (_isTomorrowWidgetUri(uri)) {
          _openTomorrowFromWidget();
        }
      }, onError: (Object error, StackTrace stackTrace) {
        debugPrint('Widget click stream error: $error');
        debugPrintStack(stackTrace: stackTrace);
      });
    } catch (error, stackTrace) {
      debugPrint('Widget click listener setup failed: $error');
      debugPrintStack(stackTrace: stackTrace);
    }
  }

  void _openTomorrowFromWidget() {
    final navigator = navigatorKey.currentState;
    if (navigator == null) return;
    navigator.pushAndRemoveUntil(
      MaterialPageRoute(
        builder: (_) => const HomeScreen(initialShowTomorrow: true),
      ),
      (route) => false,
    );
  }

  void _refreshWidgetOnResume() {
    final now = DateTime.now();
    final last = _lastLifecycleRefresh;
    if (last != null && now.difference(last) < const Duration(seconds: 2)) {
      return;
    }
    _lastLifecycleRefresh = now;
    unawaited(WidgetDataService.instance.cacheWidgetData());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      ReminderService.instance.reconcile();
      _refreshWidgetOnResume();
    }
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      navigatorKey: navigatorKey,
      debugShowCheckedModeBanner: false,

      // The app uses light mode only.
      theme: AppTheme.light,

      home: widget.openTomorrowOnLaunch
          ? const HomeScreen(initialShowTomorrow: true)
          : const WelcomeScreen(),
    );
  }
}
