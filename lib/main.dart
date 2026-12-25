import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'app.dart';
import 'core.dart';
import 'lock.dart';
import 'screens.dart';
import 'sheets.dart';
import 'ui.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  app.b.deviceLang = WidgetsBinding.instance.platformDispatcher.locale.languageCode;
  await app.load();
  runApp(const PocketBudget());
}

class PocketBudget extends StatefulWidget {
  const PocketBudget({super.key});
  @override
  State<PocketBudget> createState() => _PocketBudgetState();
}

class _PocketBudgetState extends State<PocketBudget> with WidgetsBindingObserver {
  bool _locked = app.lockOn, _covered = false;
  DateTime? _hiddenAt;

  @override
  void initState() {
    super.initState();
    // Registered before MaterialApp, so the back button can not reach a screen behind the lock.
    WidgetsBinding.instance.addObserver(this);
    if (app.damaged) {
      WidgetsBinding.instance.addPostFrameCallback((_) => toast(app.t('Some damaged data was skipped. A copy of the original was kept.')));
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangePlatformBrightness() => app.refresh();

  @override
  void didChangeLocales(List<Locale>? locales) {
    app.b.deviceLang = locales?.firstOrNull?.languageCode ?? 'en';
    app.refresh();
  }

  @override
  Future<bool> didPopRoute() async {
    if (!_locked) return false;
    await SystemNavigator.pop();
    return true;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      final away = _hiddenAt == null ? Duration.zero : clock().difference(_hiddenAt!);
      _hiddenAt = null;
      setState(() {
        _covered = false;
        if (app.lockOn && away > const Duration(minutes: 1)) _locked = true;
      });
      if (_locked) FocusManager.instance.primaryFocus?.unfocus();
      app.resumed();
    } else {
      _hiddenAt ??= clock();
      // Keeps the amounts out of the list of recent apps.
      if (app.lockOn && !_covered) setState(() => _covered = true);
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: app,
        builder: (context, _) => MaterialApp(
          navigatorKey: navKey,
          title: 'Pocket Budget',
          debugShowCheckedModeBanner: false,
          theme: theme(),
          locale: Locale(app.b.isAr ? 'ar' : 'en'),
          supportedLocales: const [Locale('ar'), Locale('en')],
          localizationsDelegates: const [GlobalMaterialLocalizations.delegate, GlobalWidgetsLocalizations.delegate, GlobalCupertinoLocalizations.delegate],
          builder: (context, child) => Stack(children: [
            ExcludeSemantics(excluding: _locked || _covered, child: child!),
            if (_locked)
              Positioned.fill(child: LockScreen(onOpen: () => setState(() => _locked = false)))
            else if (_covered)
              Positioned.fill(child: ColoredBox(color: pal.bg, child: const Center(child: Text('🔒', style: TextStyle(fontSize: 40))))),
          ]),
          home: const Home(),
        ),
      );
}

class Home extends StatefulWidget {
  const Home({super.key});
  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  /// The tab whose list is being scrolled down, where the add button steps aside.
  int? _scrolling;
  bool _down = false;

  bool _onScroll(ScrollNotification n) {
    if (n.metrics.axis != Axis.vertical || n.depth != 0) return false;
    if (n is UserScrollNotification && n.direction != ScrollDirection.idle) _down = n.direction == ScrollDirection.reverse;
    // At the top, and at the end where the page leaves empty room, the button stays.
    final away = _down && n.metrics.extentBefore >= 8 && n.metrics.extentAfter >= 8;
    if (away != (_scrolling == app.tab)) setState(() => _scrolling = away ? app.tab : null);
    return false;
  }

  static const _tabs = [('Home', Icons.home_outlined), ('History', Icons.notes), ('Goals', Icons.track_changes), ('Budget', Icons.pie_chart_outline), ('Settings', Icons.settings_outlined)];
  // Deliberately not const: a new instance makes the page rebuild when the data changes.
  // ignore_for_file: prefer_const_constructors
  static Widget _page(int i) => switch (i) { 0 => HomeTab(), 1 => HistoryTab(), 2 => GoalsTab(), 3 => BudgetTab(), _ => SettingsTab() };
  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: app,
        builder: (context, _) {
          final p = pal, i = app.tab, searching = i == 1 && app.allMonths && norm(app.search).trim().isNotEmpty;
          Widget tab(int k) => Expanded(
                child: Semantics(
                  selected: i == k,
                  button: true,
                  child: InkWell(
                    key: ValueKey('tab-$k'),
                    onTap: () => app.go(k),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 7),
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        Icon(_tabs[k].$2, size: 23, color: i == k ? p.brand : p.muted),
                        Fit(app.t(_tabs[k].$1), size: 11, color: i == k ? p.brand : p.muted, align: Alignment.center, weight: i == k ? FontWeight.w700 : FontWeight.w400),
                      ]),
                    ),
                  ),
                ),
              );
          return AnnotatedRegion<SystemUiOverlayStyle>(
            value: p.dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
            child: PopScope(
              canPop: i == 0,
              onPopInvokedWithResult: (did, _) {
                if (!did) app.go(0);
              },
              child: Scaffold(
                floatingActionButtonLocation: FloatingActionButtonLocation.centerFloat,
                floatingActionButton: _AddButton(visible: (i == 0 || i == 1 || i == 3) && _scrolling != i && MediaQuery.viewInsetsOf(context).bottom == 0),
                body: SafeArea(
                  bottom: false,
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 560),
                      child: Column(children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 8, 16, 6),
                          child: SizedBox(
                            height: 44,
                            child: Row(children: [
                              Expanded(child: Fit(i == 0 ? 'Pocket Budget' : app.t(_tabs[i].$1), size: 20)),
                              if ((i == 0 || i == 1 || i == 3) && !searching) _MonthNav(),
                            ]),
                          ),
                        ),
                        Expanded(
                          child: NotificationListener<ScrollNotification>(
                            onNotification: _onScroll,
                            child: SingleChildScrollView(
                            key: ValueKey('page-$i'),
                            padding: EdgeInsets.fromLTRB(16, 4, 16, i == 2 || i == 4 ? 24 : 96),
                            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                            child: _page(i),
                            ),
                          ),
                        ),
                      ]),
                    ),
                  ),
                ),
                bottomNavigationBar: Material(
                  color: p.card,
                  child: SafeArea(
                    top: false,
                    child: Center(
                      heightFactor: 1,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 560),
                        child: Row(children: [
                          tab(0),
                          tab(1),
                          tab(2),
                          tab(3),
                          tab(4),
                        ]),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      );
}

/// The round add button floating above the tab bar.
class _AddButton extends StatelessWidget {
  const _AddButton({required this.visible});
  final bool visible;
  @override
  Widget build(BuildContext context) {
    final p = pal, still = MediaQuery.disableAnimationsOf(context);
    final time = still ? Duration.zero : const Duration(milliseconds: 180);
    return IgnorePointer(
      ignoring: !visible,
      child: ExcludeSemantics(
        excluding: !visible,
        child: AnimatedOpacity(
          opacity: visible ? 1 : 0,
          duration: time,
          child: AnimatedScale(
            scale: visible ? 1 : .6,
            duration: time,
            curve: Curves.easeOut,
            child: Tooltip(
              message: app.t('Add transaction'),
              child: Container(
                width: 60,
                height: 60,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: p.dark ? const [Color(0xff5eead4), Color(0xff2dd4bf)] : const [Color(0xff14927f), Color(0xff0f766e)]),
                  boxShadow: [BoxShadow(color: p.dark ? const Color(0x80000000) : const Color(0x520f766e), blurRadius: 16, offset: const Offset(0, 6))],
                ),
                child: Material(
                  type: MaterialType.transparency,
                  child: InkWell(key: const ValueKey('add'), customBorder: const CircleBorder(), onTap: () => openTxn(null), child: Icon(Icons.add_rounded, color: p.onBrand, size: 32)),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _MonthNav extends StatelessWidget {
  const _MonthNav();
  @override
  Widget build(BuildContext context) {
    Widget arrow(IconData i, int n, String tip) => IconButton(
          tooltip: tip,
          icon: Icon(i, size: 22, color: pal.muted),
          onPressed: () {
            app.month = addMonths(app.month, n);
            app.refresh();
          },
        );
    return Container(
      decoration: BoxDecoration(color: pal.card, borderRadius: BorderRadius.circular(99)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        arrow(Icons.chevron_left, -1, 'Previous month'),
        SizedBox(width: 100, child: Fit(app.b.monthLabel(app.month), size: 14, align: Alignment.center)),
        arrow(Icons.chevron_right, 1, 'Next month'),
      ]),
    );
  }
}
