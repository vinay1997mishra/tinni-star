const List<int> rocketStageTargets = <int>[
  75000,
  112500,
  156250,
  206250,
  262500,
  325000,
  393750,
  468750,
  550000,
  637500,
  731250,
  831250,
  937500,
  1050000,
  1168750,
  1293750,
  1425000,
  1562500,
];

/// Calculates Rocket progress against cumulative room gift totals.
///
/// Each target is a milestone total, not an amount to add to the previous
/// milestone. Values returned here drive both the Rocket panel and its tests.
Map<String, num> calculateRocketProgress(int total) {
  final safeTotal = total < 0 ? 0 : total;
  var completed = 0;
  for (final target in rocketStageTargets) {
    if (safeTotal >= target) {
      completed++;
    } else {
      break;
    }
  }

  final allComplete = completed == rocketStageTargets.length;
  final currentTarget = allComplete
      ? rocketStageTargets.last
      : rocketStageTargets[completed];
  final currentProgress = allComplete ? rocketStageTargets.last : safeTotal;
  final percent = allComplete
      ? 1.0
      : (currentProgress / currentTarget).clamp(0.0, 1.0);

  return <String, num>{
    'completed': completed,
    'current_progress': currentProgress,
    'current_target': currentTarget,
    'percent': percent,
  };
}
