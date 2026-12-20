import 'package:flutter/widgets.dart';

/// The media engine is shared between video pages. Only full-screen routes
/// transfer playback ownership. A shelf can also open above a comments dialog.
class TvPageObserver extends RouteObserver<PageRoute<dynamic>> {
  final _pages = <PageRoute<dynamic>>[];

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route is! PageRoute<dynamic>) return;
    final previous = _pages.lastOrNull;
    _pages.add(route);
    super.didPush(route, previous);
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route is! PageRoute<dynamic>) return;
    final wasTop = _pages.lastOrNull == route;
    _pages.remove(route);
    super.didPop(route, wasTop ? _pages.lastOrNull : null);
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    final wasTop = _pages.lastOrNull == route;
    _pages.remove(route);
    if (wasTop && _pages.isNotEmpty) {
      // RouteObserver only dispatches didPopNext from didPop. Removing a
      // foreground shelf reveals exactly the same page as pressing BACK.
      super.didPop(route, _pages.last);
    }
    super.didRemove(route, previousRoute);
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    final index = oldRoute is PageRoute<dynamic>
        ? _pages.indexOf(oldRoute)
        : -1;
    if (index != -1) {
      if (newRoute is PageRoute<dynamic>) {
        _pages[index] = newRoute;
      } else {
        _pages.removeAt(index);
      }
    }
    super.didReplace(newRoute: newRoute, oldRoute: oldRoute);
  }
}
