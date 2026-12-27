import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import '../controllers/app_scope.dart';
import '../controllers/player_controller.dart';
import '../core/theme/app_theme.dart';
import '../widgets/mini_player.dart';
import 'home_screen.dart';
import 'library_screen.dart';
import 'settings_screen.dart';
import 'downloads_screen.dart';
import '../core/utils/formatters.dart';
import 'search_screen.dart';

class MainShell extends StatefulWidget {
  const MainShell({super.key});

  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> {

  DateTime? _lastShownErrorTime;
  bool _initialized = false;
  PlayerController? _player;

  static const _screens = <Widget>[
    HomeScreen(),
    DownloadsScreen(),
    LibraryScreen(),
    LibraryScreen(favourites: true),
  ];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_initialized) {
      _initialized = true;
      final scope = AppScope.of(context);
      _player = scope.player;
      _player!.addListener(_handlePlayerFeedback);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) scope.home.load();
      });
    }
  }

  void _handlePlayerFeedback() {
    if (!mounted) return;
    final player = _player;
    if (player == null) return;

    final status = player.statusMessage;
    if (status != null) {
      player.consumeStatusMessage();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(status),
          duration: const Duration(seconds: 2),
        ),
      );
    }

    final error = player.lastError;
    if (error != null && error.timestamp != _lastShownErrorTime) {
      _lastShownErrorTime = error.timestamp;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(error.message),
          backgroundColor: AppTheme.surfaceElevated,
          action: error.canRetry
              ? SnackBarAction(
                  label: 'Retry',
                  textColor: AppTheme.primarySoft,
                  onPressed: player.retryCurrentTrack,
                )
              : null,
        ),
      );
    }
  }

  @override
  void dispose() {
    _player?.removeListener(_handlePlayerFeedback);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: _screens.length,
      child: Scaffold(
        body: DecoratedBox(
          decoration: const BoxDecoration(gradient: AppTheme.heroGradient),
          child: SafeArea(
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 12, 12, 8),
                  child: Row(children: [
                    Expanded(child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('KHAYAAL', style: TextStyle(
                          color: AppTheme.primarySoft, letterSpacing: 2.5,
                          fontSize: 11, fontWeight: FontWeight.w800)),
                        const SizedBox(height: 4),
                        Text(Formatters.greetingForHour(DateTime.now().hour),
                          maxLines: 1, overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.headlineSmall),
                      ],
                    )),
                    IconButton.filledTonal(
                      tooltip: 'Search', icon: const Icon(Icons.search_rounded),
                      style: IconButton.styleFrom(backgroundColor: AppTheme.surfaceElevated,
                        foregroundColor: AppTheme.textPrimary),
                      onPressed: () => Navigator.push(context,
                        MaterialPageRoute<void>(builder: (_) => const _SearchPage())),
                    ),
                    IconButton(
                      tooltip: 'Settings', icon: const Icon(Icons.tune_rounded),
                      onPressed: () => Navigator.push(context,
                        MaterialPageRoute<void>(builder: (_) => const SettingsScreen())),
                    ),
                  ]),
                ),
                Container(
                  margin: const EdgeInsets.fromLTRB(12, 8, 12, 12),
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    color: AppTheme.surface, borderRadius: BorderRadius.circular(18)),
                  child: TabBar(
                    dividerColor: Colors.transparent,
                    indicatorSize: TabBarIndicatorSize.tab,
                    indicator: BoxDecoration(gradient: AppTheme.accentGradient,
                      borderRadius: BorderRadius.circular(14)),
                    labelPadding: const EdgeInsets.symmetric(horizontal: 3),
                    labelColor: Colors.white,
                    unselectedLabelColor: AppTheme.textSecondary,
                    labelStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                    tabs: [
                      for (final label in const ['Home','Downloads','Playlists','Favourites'])
                        Tab(height: 40, child: FittedBox(
                          fit: BoxFit.scaleDown, child: Text(label, maxLines: 1))),
                    ],
                  ),
                ),
                Expanded(child: Stack(children: [
                  Positioned.fill(child: ScrollConfiguration(
                    behavior: ScrollConfiguration.of(context).copyWith(
                      dragDevices: {...ScrollConfiguration.of(context).dragDevices,
                        PointerDeviceKind.mouse},
                    ),
                    child: const TabBarView(children: _screens),
                  )),
                  const Positioned(left: 0, right: 0, bottom: 0, child: MiniPlayer()),
                ])),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SearchPage extends StatelessWidget {
  const _SearchPage();
  @override
  Widget build(BuildContext context) => const Scaffold(
    body: SafeArea(child: Stack(children: [
      Positioned.fill(child: SearchScreen()),
      Positioned(left: 0, right: 0, bottom: 0, child: MiniPlayer()),
    ])),
  );
}
