import 'package:PiliPlus/pages/tv/page_observer.dart';
import 'package:PiliPlus/utils/platform_utils.dart';
import 'package:flutter/widgets.dart';
import 'package:get/get_core/src/get_main.dart';
import 'package:get/get_navigation/src/extension_navigation.dart';
import 'package:get/get_navigation/src/routes/default_route.dart'
    show GetPageRoute;

final RouteObserver<PageRoute<dynamic>> routeObserver = PlatformUtils.isTV
    ? TvPageObserver()
    : RouteObserver<GetPageRoute>();

mixin RouteAwareMixin<T extends StatefulWidget> on State<T>, RouteAware {
  @override
  void initState() {
    super.initState();
    if (!PlatformUtils.isTV) {
      routeObserver.subscribe(this, Get.routing.route as GetPageRoute);
    }
  }

  PageRoute<dynamic>? _tvPage;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!PlatformUtils.isTV) return;
    // A player may finish building after a dialog or another page opens.
    // Get.routing then refers to that newer route, not to this widget.
    final route = ModalRoute.of(context);
    if (route is! PageRoute<dynamic> || identical(route, _tvPage)) return;
    if (_tvPage != null) routeObserver.unsubscribe(this);
    _tvPage = route;
    routeObserver.subscribe(this, route);
  }

  @override
  void dispose() {
    routeObserver.unsubscribe(this);
    super.dispose();
  }
}
