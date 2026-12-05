import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'features/account.dart';
import 'features/auth.dart';
import 'features/cart.dart';
import 'features/checkout.dart';
import 'features/club.dart';
import 'features/home.dart';
import 'features/orders.dart';
import 'features/payment_result.dart';
import 'features/product.dart';
import 'features/shell.dart';
import 'features/shop.dart';
import 'features/splash.dart';
import 'state.dart';

final _rootKey = GlobalKey<NavigatorState>(debugLabel: 'root');

CustomTransitionPage<void> _page(GoRouterState s, Widget child) => CustomTransitionPage<void>(
      key: s.pageKey,
      child: child,
      transitionDuration: const Duration(milliseconds: 240),
      reverseTransitionDuration: const Duration(milliseconds: 200),
      transitionsBuilder: (ctx, a, sec, c) {
        if (MediaQuery.disableAnimationsOf(ctx)) return c;
        final curved = CurvedAnimation(parent: a, curve: Curves.easeOutCubic);
        return FadeTransition(opacity: curved, child: SlideTransition(position: Tween(begin: const Offset(0, .03), end: Offset.zero).animate(curved), child: c));
      },
    );

GoRouter buildRouter(Ref ref) {
  final auth = ValueNotifier<int>(0);
  ref.listen(authProvider, (_, _) => auth.value++);
  return GoRouter(
    navigatorKey: _rootKey,
    initialLocation: '/',
    refreshListenable: auth,
    redirect: (context, state) {
      final u = ref.read(authProvider);
      final path = state.uri.path;
      const guarded = ['/checkout', '/orders', '/addresses', '/inbox'];
      if (u.hasValue && u.value == null && guarded.any((g) => path.startsWith(g))) {
        return '/auth?from=${Uri.encodeComponent(state.uri.toString())}';
      }
      if (path.startsWith('/pay/') && !isDemoBuild) return '/home';
      return null;
    },
    routes: [
      GoRoute(path: '/', pageBuilder: (c, s) => NoTransitionPage(child: const SplashScreen())),
      StatefulShellRoute.indexedStack(
        builder: (c, s, shell) => AppShell(shell: shell),
        branches: [
          StatefulShellBranch(routes: [GoRoute(path: '/home', pageBuilder: (c, s) => const NoTransitionPage(child: HomeScreen()))]),
          StatefulShellBranch(routes: [GoRoute(path: '/shop', pageBuilder: (c, s) => const NoTransitionPage(child: ShopScreen()))]),
          StatefulShellBranch(routes: [GoRoute(path: '/club', pageBuilder: (c, s) => const NoTransitionPage(child: ClubScreen()))]),
          StatefulShellBranch(routes: [GoRoute(path: '/account', pageBuilder: (c, s) => const NoTransitionPage(child: AccountScreen()))]),
        ],
      ),
      GoRoute(path: '/product/:slug', parentNavigatorKey: _rootKey, pageBuilder: (c, s) => _page(s, ProductScreen(slug: s.pathParameters['slug']!, heroTag: s.extra is String ? s.extra as String : null))),
      GoRoute(path: '/cart', parentNavigatorKey: _rootKey, pageBuilder: (c, s) => _page(s, const CartScreen())),
      GoRoute(path: '/auth', parentNavigatorKey: _rootKey, pageBuilder: (c, s) => _page(s, AuthScreen(from: s.uri.queryParameters['from']))),
      GoRoute(path: '/checkout', parentNavigatorKey: _rootKey, pageBuilder: (c, s) => _page(s, const CheckoutScreen())),
      GoRoute(path: '/pay/:id', parentNavigatorKey: _rootKey, pageBuilder: (c, s) => _page(s, DemoGatewayScreen(orderId: s.pathParameters['id']!))),
      GoRoute(path: '/payment/:id', parentNavigatorKey: _rootKey, pageBuilder: (c, s) => _page(s, PaymentResultScreen(orderId: s.pathParameters['id']!))),
      GoRoute(path: '/orders', parentNavigatorKey: _rootKey, pageBuilder: (c, s) => _page(s, const OrdersScreen()), routes: [
        GoRoute(path: ':id', parentNavigatorKey: _rootKey, pageBuilder: (c, s) => _page(s, OrderDetailScreen(id: s.pathParameters['id']!))),
      ]),
      GoRoute(path: '/addresses', parentNavigatorKey: _rootKey, pageBuilder: (c, s) => _page(s, const AddressesScreen())),
      GoRoute(path: '/inbox', parentNavigatorKey: _rootKey, pageBuilder: (c, s) => _page(s, const InboxScreen())),
      GoRoute(path: '/policy/:kind', parentNavigatorKey: _rootKey, pageBuilder: (c, s) => _page(s, PolicyScreen(kind: s.pathParameters['kind']!))),
      GoRoute(path: '/support', parentNavigatorKey: _rootKey, pageBuilder: (c, s) => _page(s, SupportScreen(orderNo: s.uri.queryParameters['order']))),
    ],
  );
}

final routerProvider = Provider<GoRouter>((ref) => buildRouter(ref));
