import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart'
    show BuildContext, FadeTransition, GlobalKey, NavigatorState, Page, Widget;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart' show MaterialPage;

import 'accounts/accounts_screen.dart';
import 'albums/album_screen.dart';
import 'albums/albums_screen.dart';
import 'auth/auth_controller.dart';
import 'auth/new_password_screen.dart';
import 'auth/sign_in_screen.dart';
import 'backup/backup_screen.dart';
import 'favorites/favorites_screen.dart';
import 'home_shell.dart';
import 'library/asset_tile.dart';
import 'library/timeline_screen.dart';
import 'people/people_screen.dart';
import 'people/person_screen.dart';
import 'search/search_screen.dart';
import 'problem/problem_screen.dart';
import 'report/report_screen.dart';
import 'settings/about_screen.dart';
import 'settings/search_settings_screen.dart';
import 'settings/settings_frame.dart';
import 'settings/settings_screen.dart';
import 'setup/ready_screen.dart';
import 'setup/setup_screen.dart';
import 'trash/trash_screen.dart';
import 'viewer/viewer_screen.dart';

/// Route paths. Build links with the helpers, never by hand.
abstract final class Routes {
  static const signIn = '/sign-in';
  static const setup = '/setup';
  static const newPassword = '/new-password';
  static const ready = '/ready';
  static const timeline = '/';
  static const albums = '/albums';
  static const favorites = '/favorites';
  static const people = '/people';
  static const backup = '/backup';
  static const search = '/search';
  static const settings = '/settings';
  static const accounts = '/settings/accounts';
  static const searchSettings = '/settings/search';
  static const trash = '/settings/trash';
  static const about = '/settings/about';
  static const problem = '/settings/problem';
  static const testReport = '/settings/test-report';

  static String asset(String id) => '/asset/$id';
  static String album(String id) => '/albums/$id';
  static String person(String id) => '/people/$id';
}

/// In a wide window the side bar is around these pages too, and has to
/// stay in its place while they open.
Page<void> _settingsPage(
  BuildContext context,
  GoRouterState state,
  Widget child,
) => SettingsFrame.isWide(context)
    ? NoTransitionPage(key: state.pageKey, child: child)
    : MaterialPage(key: state.pageKey, child: child);

final routerProvider = Provider<GoRouter>((ref) {
  // In the browser, an open photo or album shows in the address, so that
  // refreshing the page or sharing the address leads back to it. Every
  // page here can be opened from its address alone.
  GoRouter.optionURLReflectsImperativeAPIs = true;

  // The router is created once; this notifier makes it re-run its
  // redirect whenever the session changes.
  final authChanged = ValueNotifier<int>(0);
  ref.listen(authControllerProvider, (_, _) => authChanged.value++);
  ref.onDispose(authChanged.dispose);

  final root = GlobalKey<NavigatorState>();
  final router = GoRouter(
    navigatorKey: root,
    initialLocation: Routes.timeline,
    refreshListenable: authChanged,
    redirect: (context, state) {
      final at = state.matchedLocation;
      const outside = {Routes.signIn, Routes.setup, Routes.newPassword};
      return switch (ref.read(authControllerProvider)) {
        SignedOut() =>
          at == Routes.signIn || at == Routes.setup ? null : Routes.signIn,
        MustChoosePassword() =>
          at == Routes.newPassword ? null : Routes.newPassword,
        // Setting up ends with what to do next.
        SignedIn()
            when at == Routes.setup &&
                ref.read(authControllerProvider.notifier).justSetUp =>
          Routes.ready,
        SignedIn() => outside.contains(at) ? Routes.timeline : null,
      };
    },
    routes: [
      GoRoute(
        path: Routes.signIn,
        builder: (context, state) => const SignInScreen(),
      ),
      GoRoute(
        path: Routes.setup,
        builder: (context, state) => SetupScreen(
          // The link may be opened where this page already is.
          key: ValueKey(state.uri.query),
          code: state.uri.queryParameters['code'] ?? '',
          serverAddress: state.uri.queryParameters['server'] ?? '',
        ),
      ),
      GoRoute(
        path: Routes.ready,
        builder: (context, state) => const ReadyScreen(),
      ),
      GoRoute(
        path: Routes.newPassword,
        builder: (context, state) => const NewPasswordScreen(),
      ),
      StatefulShellRoute.indexedStack(
        builder: (context, state, shell) => HomeShell(shell: shell),
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: Routes.timeline,
                builder: (context, state) => const TimelineScreen(),
                // Whole screens above the frame. Under Photos, so that
                // opened from their address they still lead back.
                routes: [
                  GoRoute(
                    path: Routes.settings.substring(1),
                    parentNavigatorKey: root,
                    pageBuilder: (context, state) =>
                        _settingsPage(context, state, const SettingsScreen()),
                    routes: [
                      GoRoute(
                        path: 'accounts',
                        parentNavigatorKey: root,
                        pageBuilder: (context, state) => _settingsPage(
                          context,
                          state,
                          const AccountsScreen(),
                        ),
                      ),
                      GoRoute(
                        path: 'search',
                        parentNavigatorKey: root,
                        pageBuilder: (context, state) => _settingsPage(
                          context,
                          state,
                          const SearchSettingsScreen(),
                        ),
                      ),
                      GoRoute(
                        path: 'trash',
                        parentNavigatorKey: root,
                        pageBuilder: (context, state) =>
                            _settingsPage(context, state, const TrashScreen()),
                      ),
                      GoRoute(
                        path: 'about',
                        parentNavigatorKey: root,
                        pageBuilder: (context, state) =>
                            _settingsPage(context, state, const AboutScreen()),
                      ),
                      GoRoute(
                        path: 'problem',
                        parentNavigatorKey: root,
                        builder: (context, state) => const ProblemScreen(),
                      ),
                      GoRoute(
                        path: 'test-report',
                        parentNavigatorKey: root,
                        builder: (context, state) => const ReportScreen(),
                      ),
                    ],
                  ),
                  GoRoute(
                    path: Routes.backup.substring(1),
                    parentNavigatorKey: root,
                    pageBuilder: (context, state) =>
                        _settingsPage(context, state, const BackupScreen()),
                  ),
                ],
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: Routes.albums,
                builder: (context, state) => const AlbumsScreen(),
                routes: [
                  GoRoute(
                    path: ':id',
                    builder: (context, state) =>
                        AlbumScreen(albumId: state.pathParameters['id']!),
                  ),
                ],
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: Routes.favorites,
                builder: (context, state) => const FavoritesScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: Routes.people,
                builder: (context, state) => const PeopleScreen(),
                routes: [
                  GoRoute(
                    path: ':id',
                    builder: (context, state) {
                      final id = state.pathParameters['id']!;
                      return PersonScreen(key: ValueKey(id), personId: id);
                    },
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
      GoRoute(
        path: Routes.search,
        builder: (context, state) => const SearchScreen(),
      ),
      // The viewer covers the whole screen, so it sits outside the shell.
      GoRoute(
        path: '/asset/:id',
        pageBuilder: (context, state) {
          final source = state.extra;
          return CustomTransitionPage<void>(
            key: state.pageKey,
            transitionDuration: const Duration(milliseconds: 220),
            reverseTransitionDuration: const Duration(milliseconds: 200),
            // The picture itself grows from its tile; the rest fades.
            transitionsBuilder: (context, animation, _, child) =>
                FadeTransition(opacity: animation, child: child),
            child: ViewerScreen(
              assetId: state.pathParameters['id']!,
              // Missing when the page was opened from its address.
              source: source is AssetSource ? source : null,
            ),
          );
        },
      ),
    ],
  );
  ref.onDispose(router.dispose);
  return router;
});
