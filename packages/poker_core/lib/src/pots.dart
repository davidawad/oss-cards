import 'dart:math';

class Pot {
  const Pot(this.amount, this.eligible);
  final int amount;
  final List<int> eligible;
  Map<String, Object> toJson() => {'amount': amount, 'eligible': eligible};
}

/// Splits what each seat put in into a main pot and side pots.
/// [live] marks seats that have not folded.
List<Pot> buildPots(List<int> committed, List<bool> live) {
  final n = committed.length;
  final levels = {
    for (var i = 0; i < n; i++)
      if (live[i] && committed[i] > 0) committed[i]
  }.toList()
    ..sort();
  final pots = <Pot>[];
  var prev = 0;
  for (final level in levels) {
    final amount = committed.fold<int>(
        0, (s, c) => s + (min<int>(c, level) - min<int>(c, prev)));
    pots.add(Pot(amount, [
      for (var i = 0; i < n; i++)
        if (live[i] && committed[i] >= level) i
    ]));
    prev = level;
  }
  // Folded money above the top live level belongs to the last pot.
  final over = committed.fold<int>(0, (s, c) => s + max(0, c - prev));
  if (over > 0 && pots.isNotEmpty) {
    final last = pots.removeLast();
    pots.add(Pot(last.amount + over, last.eligible));
  }
  return pots;
}
