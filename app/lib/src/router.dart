import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'albums/album_screen.dart';
import 'albums/albums_screen.dart';
import 'auth/auth_controller.dart';
import 'auth/sign_in_screen.dart';
import 'backup/backup_screen.dart';
import 'home_shell.dart';
import 'library/timeline_screen.dart';
import 'search/search_screen.dart';
import 'viewer/viewer_screen.dart';

/// Route paths. Build links with the helpers, never by hand.
abstract final class Routes {
  static const signIn = '/sign-in';
  static const timeline = '/';
  static const albums = '/albums';
  static const backup = '/backup';
  static const search = '/search';

  static String asset(String id) => '/asset/$id';
  static String album(String id) => '/albums/$id';
}

final routerProvider = Provider<GoRouter>((ref) {
  // The router is created once; this notifier makes it re-run its
  // redirect whenever the session changes.
  final authChanged = ValueNotifier<int>(0);
  ref.listen(authControllerProvider, (_, _) => authChanged.value++);
  ref.onDispose(authChanged.dispose);

  final router = GoRouter(
    initialLocation: Routes.timeline,
    refreshListenable: authChanged,
    redirect: (context, state) {
      final signedIn = ref.read(authControllerProvider) is SignedIn;
      final atSignIn = state.matchedLocation == Routes.signIn;
      if (!signedIn) return atSignIn ? null : Routes.signIn;
      if (atSignIn) return Routes.timeline;
      return null;
    },
    routes: [
      GoRoute(
        path: Routes.signIn,
        builder: (context, state) => const SignInScreen(),
      ),
      StatefulShellRoute.indexedStack(
        builder: (context, state, shell) => HomeShell(shell: shell),
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: Routes.timeline,
                builder: (context, state) => const TimelineScreen(),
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
                path: Routes.backup,
                builder: (context, state) => const BackupScreen(),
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
        builder: (context, state) =>
            ViewerScreen(assetId: state.pathParameters['id']!),
      ),
    ],
  );
  ref.onDispose(router.dispose);
  return router;
});
