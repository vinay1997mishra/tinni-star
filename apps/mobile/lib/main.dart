import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_svga/flutter_svga.dart';

import 'app/tinnistar_app.dart';
import 'infra/crash_reporter.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  // Gift SVGA disk cache (Tinni, 2026-12-07): SVGA files stay on the phone
  // disk for a year (200 MB max) so a gift's animation plays instantly
  // without re-downloading.
  SVGACache.shared.setMaxAge(const Duration(days: 365));
  SVGACache.shared.setMaxCacheSize(200 * 1024 * 1024);
  CrashReporter.install();
  runZonedGuarded(
    () => runApp(const TinniStarApp()),
    (error, stack) => CrashReporter.report(error.toString(), stack: stack),
  );
}
