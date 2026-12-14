import 'package:material_ui/material_ui.dart';

/// Single-page + navigation-lock guard — PERMANENT rule (Mr. Wrong, 2026-12-07):
/// - Koi bhi tab karne par ek hi page khulna chahiye; 10 baar lagatar tab
///   karne par bhi sirf 1 page khule.
/// - Ek page khulne ke baad, jab tak wo page band nahi hota, tab tak dusra
///   page nahi khulega — ek hi time par ek hi page.
/// - Kisi bhi tab me same time ek ka hi response hoga: ek navigation chal
///   rahi ho to dusri ignore hoti hai.
///
/// How it works: a page/sheet/dialog may only be opened from the route
/// that is currently visible on top ([ModalRoute.isCurrent]). A tap coming
/// from a page that is already buried under an open sheet/dialog/page is
/// ignored, so rapid or simultaneous taps can never stack duplicate pages.
/// A page that is already open may itself open the next page (its route is
/// current), so real flows like sheet -> detail page keep working.
///
/// GAME BET IS EXCLUDED: bet buttons ([GreedyGirl]/[FruitParty] bet taps)
/// must respond to every tap, however fast or repeated. Bet handlers never
/// call this guard.
class NavGuard {
  NavGuard._();

  /// Last route opened through [push], while it is still on the stack.
  static Route<dynamic>? _guardedRoute;

  /// How many guarded sheets/dialogs/pickers are currently open.
  static int _overlayDepth = 0;

  static bool _canOpen(BuildContext context) {
    final route = ModalRoute.of(context);
    if (route == null) {
      // Context sits above any route (app shell): allow only when no
      // guarded page/sheet/dialog is currently open.
      final open = _guardedRoute;
      if (open != null && open.isActive) return false;
      if (_overlayDepth > 0) return false;
      return true;
    }
    // Only the visible (top) page may open the next page.
    return route.isCurrent;
  }

  /// Guarded [Navigator.push]: opens [route] only when no other page is
  /// currently open on top of the calling page. Returns a completed
  /// `null` future when the tap is ignored.
  static Future<T?> push<T>(BuildContext context, Route<T> route) {
    if (!_canOpen(context)) return Future<T?>.value(null);
    try {
      final future = Navigator.of(context).push<T>(route);
      _guardedRoute = route;
      return future;
    } catch (_) {
      rethrow;
    }
  }

  /// Guarded [Navigator.pushNamed].
  static Future<T?> pushNamed<T extends Object?>(
    BuildContext context,
    String routeName, {
    Object? arguments,
  }) {
    if (!_canOpen(context)) return Future<T?>.value(null);
    return Navigator.of(context).pushNamed<T>(routeName, arguments: arguments);
  }

  /// Guarded [showModalBottomSheet]: opens the sheet only when no other
  /// page/sheet/dialog is currently open on top of the calling page.
  static Future<T?> showSheet<T>({
    required BuildContext context,
    required WidgetBuilder builder,
    Color? backgroundColor,
    double? elevation,
    bool isDismissible = true,
    bool enableDrag = true,
    bool? isScrollControlled,
    Color? barrierColor,
    String? barrierLabel,
    bool useSafeArea = false,
    ShapeBorder? shape,
    BoxConstraints? constraints,
    bool showDragHandle = false,
    bool useRootNavigator = false,
    RouteSettings? routeSettings,
    Clip? clipBehavior,
    Offset? anchorPoint,
  }) {
    if (!_canOpen(context)) return Future<T?>.value(null);
    _overlayDepth++;
    final Future<T?> future;
    try {
      future = showModalBottomSheet<T>(
      context: context,
      builder: builder,
      backgroundColor: backgroundColor,
      elevation: elevation,
      isDismissible: isDismissible,
      enableDrag: enableDrag,
      isScrollControlled: isScrollControlled ?? false,
      barrierColor: barrierColor,
      barrierLabel: barrierLabel,
      useSafeArea: useSafeArea,
      shape: shape,
      constraints: constraints,
      showDragHandle: showDragHandle,
      useRootNavigator: useRootNavigator,
      routeSettings: routeSettings,
      clipBehavior: clipBehavior,
      anchorPoint: anchorPoint,
    );
    } catch (_) {
      // Never let the overlay depth stick (2026-12-14): a stuck
      // depth silently blocks every later open.
      if (_overlayDepth > 0) _overlayDepth--;
      rethrow;
    }
    future.whenComplete(() {
      if (_overlayDepth > 0) _overlayDepth--;
    });
    return future;
  }

  /// Guarded [showDialog]: opens the dialog only when no other
  /// page/sheet/dialog is currently open on top of the calling page.
  /// Named [showPopup] so the wrapper never calls itself: inside this
  /// class an unqualified `showDialog(...)` would resolve to this method.
  static Future<T?> showPopup<T>({
    required BuildContext context,
    required WidgetBuilder builder,
    bool barrierDismissible = true,
    Color? barrierColor,
    String? barrierLabel,
    bool useSafeArea = true,
    bool useRootNavigator = true,
    RouteSettings? routeSettings,
    Offset? anchorPoint,
    TraversalEdgeBehavior? traversalEdgeBehavior,
  }) {
    if (!_canOpen(context)) return Future<T?>.value(null);
    _overlayDepth++;
    final Future<T?> future;
    try {
      future = showDialog<T>(
      context: context,
      builder: builder,
      barrierDismissible: barrierDismissible,
      barrierColor: barrierColor,
      barrierLabel: barrierLabel,
      useSafeArea: useSafeArea,
      useRootNavigator: useRootNavigator,
      routeSettings: routeSettings,
      anchorPoint: anchorPoint,
      traversalEdgeBehavior: traversalEdgeBehavior,
    );
    } catch (_) {
      // Never let the overlay depth stick (2026-12-14): a stuck
      // depth silently blocks every later open.
      if (_overlayDepth > 0) _overlayDepth--;
      rethrow;
    }
    future.whenComplete(() {
      if (_overlayDepth > 0) _overlayDepth--;
    });
    return future;
  }

  /// Guarded [showDatePicker]: opens the picker only when no other
  /// page/sheet/dialog is currently open on top of the calling page.
  /// Named [pickDate] so the wrapper never calls itself.
  static Future<DateTime?> pickDate({
    required BuildContext context,
    required DateTime initialDate,
    required DateTime firstDate,
    required DateTime lastDate,
    DateTime? currentDate,
    DatePickerEntryMode initialEntryMode = DatePickerEntryMode.calendar,
    SelectableDayPredicate? selectableDayPredicate,
    String? helpText,
    String? cancelText,
    String? confirmText,
    String? errorFormatText,
    String? errorInvalidText,
    String? fieldHintText,
    String? fieldLabelText,
    TextInputType? keyboardType,
    Widget Function(BuildContext, Widget?)? builder,
    RouteSettings? routeSettings,
    Offset? anchorPoint,
  }) {
    if (!_canOpen(context)) return Future<DateTime?>.value(null);
    _overlayDepth++;
    final Future<DateTime?> future;
    try {
      future = showDatePicker(
      context: context,
      initialDate: initialDate,
      firstDate: firstDate,
      lastDate: lastDate,
      currentDate: currentDate,
      initialEntryMode: initialEntryMode,
      selectableDayPredicate: selectableDayPredicate,
      helpText: helpText,
      cancelText: cancelText,
      confirmText: confirmText,
      errorFormatText: errorFormatText,
      errorInvalidText: errorInvalidText,
      fieldHintText: fieldHintText,
      fieldLabelText: fieldLabelText,
      keyboardType: keyboardType,
      builder: builder,
      routeSettings: routeSettings,
      anchorPoint: anchorPoint,
    );
    } catch (_) {
      // Never let the overlay depth stick (2026-12-14): a stuck
      // depth silently blocks every later open.
      if (_overlayDepth > 0) _overlayDepth--;
      rethrow;
    }
    future.whenComplete(() {
      if (_overlayDepth > 0) _overlayDepth--;
    });
    return future;
  }
}
