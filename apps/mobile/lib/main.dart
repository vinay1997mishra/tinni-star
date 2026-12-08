import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_svga/flutter_svga.dart';
import 'package:livekit_client/livekit_client.dart';

import 'app/tinnistar_app.dart';
import 'infra/crash_reporter.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  // LiveKit voice (Tinni, 2026-12-08): initialise once at startup so
  // the LiveKit adapter can connect without a first-call delay. This
  // is best-effort — a failure here must never break startup, and
  // Agora voice works without it.
  unawaited(
    LiveKitClient.initialize().then<void>((_) {}, onError: (_) {}),
  );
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
