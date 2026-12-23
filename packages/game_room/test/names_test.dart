import 'package:game_room/game_room.dart';
import 'package:test/test.dart';

void main() {
  test('made-up levels come out in the intended proportions', () {
    // Neighbouring seats use neighbouring seeds, so those must differ too.
    final all = <String, int>{};
    var allSame = 0;
    for (var crew = 1; crew <= 3000; crew++) {
      final table = [for (var i = 1; i <= 5; i++) levelFor(crew + i * 7919, 'mixed')];
      for (final l in table) {
        all[l] = (all[l] ?? 0) + 1;
      }
      if (table.toSet().length == 1) allSame++;
    }
    for (final (l, share) in const [('easy', 1 / 3), ('medium', 1 / 3), ('hard', 1 / 6), ('expert', 1 / 6)]) {
      expect(all[l]! / 15000, closeTo(share, .02), reason: '$all');
    }
    // By chance: 2/3^5 + 2/6^5, or 0.85% of tables.
    expect(allSame / 3000, lessThan(.02), reason: '$allSame');
  });

  test('names differ at a table and avoid taken ones', () {
    for (var crew = 1; crew < 500; crew++) {
      final n = madeUpNames(crew, 'nick', 9, taken: {'Lucky Otis'});
      expect({for (final x in n) x.split(' ').last}, hasLength(9));
      expect(n.where((x) => x.endsWith('Otis')), isEmpty);
      expect(n.every((x) => x.length <= 24), isTrue);
    }
  });
}
