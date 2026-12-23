import 'dart:convert';

import 'package:game_config/game_config.dart';
import 'package:test/test.dart';

final schema = Schema([
  const Key('table.seats', IntKind(2, 10), 6, 'Seats', 'd'),
  const Key('ui.theme', ChoiceKind({'a': 'A', 'b': 'B'}), 'a', 'Theme', 'd'),
  const Key('solver.bets', NumsKind(0, 5), [0.5], 'Bets', 'd'),
], packs: [
  const Pack('duel', 'Duel', 'd', {'table.seats': 2}),
  const Pack('plain', 'Plain', 'd', {'ui.theme': 'b'}),
]);

void main() {
  test('layers: default, pack, user', () {
    var c = Config(schema);
    expect(c.explain('table.seats'), (6, Origin.fallback));
    c = c.withPack('duel');
    expect(c.explain('table.seats'), (2, Origin.pack));
    c = c.set('table.seats', 4);
    expect(c.explain('table.seats'), (4, Origin.user));
    expect(c.reset('table.seats')['table.seats'], 2);
    expect(Config(schema, pack: 'duel').withPack('plain')['table.seats'], 6);
  });
  test('unknown keys, wrong types and ranges are refused', () {
    expect(() => Config(schema).set('table.seatz', 3), throwsA(isA<ConfigError>()));
    expect(() => Config(schema).set('table.seats', 99), throwsA(anything));
    expect(() => Config(schema).set('solver.bets', [9]), throwsA(anything));
    expect(() => Schema([const Key('a.b', IntKind(0, 1), 5, '', '')]),
        throwsA(isA<ConfigError>()));
    expect(
        () => Schema(const [], packs: [
              const Pack('x', '', '', {'no.key': 1})
            ]),
        throwsA(isA<ConfigError>()));
  });
  test('a damaged file loads what it can', () {
    final (c, problems) = Config.load(
        schema,
        jsonDecode('{"pack":"gone","user":{"table.seats":3,'
            '"ui.theme":"zzz","old.key":1}}'));
    expect(c['table.seats'], 3);
    expect(c['ui.theme'], 'a');
    expect(problems, hasLength(3));
    final (again, none) =
        Config.load(schema, jsonDecode(jsonEncode(c.toJson())));
    expect(none, isEmpty);
    expect(again.resolved(), c.resolved());
  });
}
