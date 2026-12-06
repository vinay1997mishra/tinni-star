import 'dart:async';

import 'package:flutter/widgets.dart';

import 'app/tinnistar_app.dart';
import 'infra/crash_reporter.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  CrashReporter.install();
  runZonedGuarded(
    () => runApp(const TinniStarApp()),
    (error, stack) => CrashReporter.report(error.toString(), stack: stack),
  );
}
