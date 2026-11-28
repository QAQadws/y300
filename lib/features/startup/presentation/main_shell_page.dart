import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart'
    show GlassQuality;
import 'package:y300/app/clipboard/forum_clipboard_link_host.dart';
import 'package:y300/app/navigation/main_destination_page.dart';
import 'package:y300/app/navigation/main_navigation_settings.dart';
import 'package:y300/app/navigation/main_navigation_settings_controller.dart';
import 'package:y300/app/navigation/main_shell_destination_presentation.dart';
import 'package:y300/app/settings/app_ui_style_controller.dart';
import 'package:y300/app/startup/main_shell_startup_coordinator.dart';
import 'package:y300/app/startup/main_shell_startup_host.dart';
import 'package:y300/app/startup/main_shell_library_gate.dart';
import 'package:y300/app/startup/main_shell_startup_providers.dart';
import 'package:y300/app/startup/message_attention_visibility_host.dart';
import 'package:y300/features/library_shared/presentation/selection/shelf_selection_bottom_bar.dart';
import 'package:y300/features/library_shared/presentation/selection/shelf_selection_host_providers.dart';
import 'package:y300/features/more/presentation/more_page.dart';
import 'package:y300/features/messages/application/message_attention_providers.dart';
import 'package:y300/features/messages/presentation/widgets/message_attention_icon.dart';
import 'package:y300/l10n/app_localizations.dart';
import 'package:y300/shared/widgets/navigation/navigation_dock.dart';
import 'package:y300/shared/widgets/navigation/navigation_dock_insets.dart';
import 'package:y300/shared/widgets/scroll_to_top.dart';

/// 应用主壳：承载可配置业务入口和固定的“更多”入口。
class MainShellPage extends ConsumerStatefulWidget {
  const MainShellPage({super.key});

  @override
  ConsumerState<MainShellPage> createState() => _MainShellPageState();
}

class _MainShellPageState extends ConsumerState<MainShellPage> {
  MainShellDestination? _currentDestination;
  final Set<MainShellDestination> _builtDestinations = <MainShellDestination>{};
  final Map<MainShellDestination, GlobalKey> _destinationScrollKeys = {
    for (final destination in MainShellDestination.values)
      destination: GlobalKey(
        debugLabel: 'main-shell-scroll-${destination.name}',
      ),
  };
  late final MainShellStartupCoordinator _startup;
  final _libraryReadiness = ValueNotifier<bool>(false);

  @override
  void initState() {
    super.initState();
    _startup = ref.read(mainShellStartupCoordinatorFactoryProvider).call();
    unawaited(
      _startup.start().then((_) {
        if (mounted) _libraryReadiness.value = true;
      }),
    );
  }

  @override
  void dispose() {
    _startup.dispose();
    _libraryReadiness.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ProviderScope(
      overrides: [
        mainShellLibraryReadinessProvider.overrideWithValue(_libraryReadiness),
      ],
      child: MainShellStartupHost(
        child: ValueListenableBuilder<bool>(
          valueListenable: _libraryReadiness,
          builder: (context, libraryReady, _) {
            return MainShellReadyTaskHost(
              isReady: libraryReady,
              child: _buildReadyShell(context, isReady: libraryReady),
            );
          },
        ),
      ),
    );
  }

  Widget _buildReadyShell(BuildContext context, {required bool isReady}) {
    final navigationState = ref
        .watch(mainNavigationSettingsControllerProvider)
        .value;
    if (navigationState == null) {
      return const Scaffold(
        body: SizedBox.expand(key: Key('main-shell-navigation-loading')),
      );
    }
    final settings = navigationState.settings;
    final visibleDestinations = settings.visibleDestinations;
    final visibleSet = visibleDestinations.toSet();
    _builtDestinations.removeWhere(
      (destination) => !visibleSet.contains(destination),
    );
    final currentDestination = _resolveCurrentDestination(settings);
    _currentDestination = currentDestination;
    _builtDestinations.add(currentDestination);
    final attention = ref
        .watch(messageAttentionStateProvider)
        .project(
          messagesVisible: settings.isVisible(MainShellDestination.messages),
        );
    final uiStyle =
        ref.watch(appUiStyleControllerProvider).value ??
        AppUiStyle.defaultStyle;
    final glassQuality = switch (uiStyle) {
      AppUiStyle.classic => null,
      AppUiStyle.glassPremium => GlassQuality.premium,
      AppUiStyle.glassStandard => GlassQuality.standard,
    };
    const barKey = ValueKey<String>('main-shell-navigation-bar');
    final selectedIndex = visibleDestinations.indexOf(currentDestination);
    final destinations = [
      for (final destination in visibleDestinations)
        _buildNavigationDestination(
          destination,
          tooltip: glassQuality == null ? null : '',
          showAttention: switch (destination) {
            MainShellDestination.messages => attention.messagesNavigationDot,
            MainShellDestination.more => attention.moreNavigationDot,
            _ => false,
          },
        ),
    ];
    void selectDestination(int index) {
      final destination = visibleDestinations[index];
      if (_currentDestination == destination) {
        final tabContext = _destinationScrollKeys[destination]?.currentContext;
        if (tabContext != null) {
          scrollVisibleVerticalToTop(tabContext);
        }
        return;
      }
      setState(() {
        _currentDestination = destination;
        _builtDestinations.add(destination);
      });
    }

    final selection = ref.watch(shelfSelectionHostControllerProvider);
    return ListenableBuilder(
      listenable: selection,
      builder: (context, _) {
        final overlapsBody =
            glassQuality != null &&
            !selection.isActive &&
            MediaQuery.viewInsetsOf(context).bottom == 0;
        return ForumClipboardLinkHost(
          isReady: isReady,
          allowPrompt: !selection.isActive,
          builder: (context) => MessageAttentionVisibilityHost(
            isMoreSelected: currentDestination == MainShellDestination.more,
            child: Scaffold(
              extendBody: overlapsBody,
              body: Builder(
                builder: (context) => NavigationDockInsets(
                  // The extended Scaffold body reports the laid-out bar height.
                  bottom: overlapsBody
                      ? MediaQuery.paddingOf(context).bottom
                      : 0,
                  child: IndexedStack(
                    index: MainShellDestination.values.indexOf(
                      currentDestination,
                    ),
                    children: _buildIndexedPages(
                      settings,
                      currentDestination: currentDestination,
                    ),
                  ),
                ),
              ),
              bottomNavigationBar: ShelfSelectionBottomBar(
                // Switch the layout together with Scaffold's overlap mode.
                fallback: KeyedSubtree(
                  key: const ValueKey('main-shell-navigation-fallback'),
                  child: glassQuality == null
                      ? NavigationBar(
                          key: barKey,
                          selectedIndex: selectedIndex,
                          onDestinationSelected: selectDestination,
                          destinations: destinations,
                        )
                      : NavigationDock(
                          barKey: barKey,
                          selectedIndex: selectedIndex,
                          blurPageEdge: overlapsBody,
                          quality: glassQuality,
                          onSelected: selectDestination,
                          destinations: destinations,
                        ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  MainShellDestination _resolveCurrentDestination(
    MainNavigationSettings settings,
  ) {
    final current = _currentDestination;
    if (current != null && settings.visibleDestinations.contains(current)) {
      return current;
    }
    return settings.visibleManagedDestinations.first;
  }

  NavigationDestination _buildNavigationDestination(
    MainShellDestination destination, {
    required bool showAttention,
    String? tooltip,
  }) {
    return NavigationDestination(
      key: ValueKey<String>('main-shell-destination-${destination.name}'),
      icon: _buildNavigationIcon(
        destination.icon,
        showAttention: showAttention,
      ),
      selectedIcon: _buildNavigationIcon(
        destination.selectedIcon,
        showAttention: showAttention,
      ),
      label: destination.localizedLabel(AppLocalizations.of(context)),
      tooltip: tooltip,
    );
  }

  Widget _buildNavigationIcon(IconData icon, {required bool showAttention}) {
    return MessageAttentionIcon(icon: icon, showAttention: showAttention);
  }

  List<Widget> _buildIndexedPages(
    MainNavigationSettings settings, {
    required MainShellDestination currentDestination,
  }) {
    return MainShellDestination.values
        .map((destination) {
          if (!settings.isVisible(destination) ||
              !_builtDestinations.contains(destination)) {
            return SizedBox.shrink(
              key: ValueKey<String>('main-shell-empty-${destination.name}'),
            );
          }
          final isActive = destination == currentDestination;
          return KeyedSubtree(
            key: ValueKey<String>('main-shell-page-${destination.name}'),
            child: TickerMode(
              enabled: isActive,
              child: KeyedSubtree(
                key: _destinationScrollKeys[destination],
                child: _buildPage(destination, isActive: isActive),
              ),
            ),
          );
        })
        .toList(growable: false);
  }

  Widget _buildPage(
    MainShellDestination destination, {
    required bool isActive,
  }) {
    return switch (destination) {
      MainShellDestination.more => const MorePage(),
      _ => MainDestinationPage(destination: destination, isActive: isActive),
    };
  }
}
