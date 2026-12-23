import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:table_kit/table_kit.dart';

double apart(Color a, Color b) =>
    ((a.r - b.r).abs() + (a.g - b.g).abs() + (a.b - b.b).abs());

void main() {
  final night = Skin.parse(
      'night', File('assets/themes/night.json').readAsStringSync());

  test('the scale runs from one colour to the other without turning to mud', () {
    const red = Color(0xFFE98B82), green = Color(0xFF3F9E6A);
    expect(between(red, green, 0), red);
    expect(between(red, green, 1), green);
    expect(apart(between(red, green, .0001), red), lessThan(.02));
    expect(apart(between(red, green, .9999), green), lessThan(.02));
    final mid = HSLColor.fromColor(between(red, green, .5));
    expect(mid.hue, inInclusiveRange(35, 75), reason: 'yellow on the way');
    expect(mid.saturation, greaterThan(.35));
  });

  test('plays can be told apart in every theme', () {
    for (final f in Directory('assets/themes').listSync().whereType<File>()) {
      final s = Skin.parse(f.path, f.readAsStringSync(), base: night);
      const at = [0.0, .5, .75, 1.0];
      for (var i = 0; i < at.length; i++) {
        for (var j = 0; j < i; j++) {
          expect(apart(s.scale(at[i]), s.scale(at[j])), greaterThan(.16),
              reason: '${s.label}: ${at[j]} and ${at[i]}');
        }
      }
      // Both ends are also used for numbers on the page.
      for (final k in ['low', 'high']) {
        expect(contrast(s.color(k), s.bg), greaterThan(2.7),
            reason: '${s.label} $k');
      }
    }
  });

  test('every theme that ships is listed, complete and readable', () {
    final files = {
      for (final f in Directory('assets/themes').listSync().whereType<File>())
        f.uri.pathSegments.last.replaceAll('.json', '')
    };
    expect(files, builtInThemes.toSet());
    final names = <String>{};
    for (final id in builtInThemes) {
      final s = Skin.parse(
          id, File('assets/themes/$id.json').readAsStringSync(), base: night);
      expect(names.add(s.label), isTrue, reason: '${s.label} twice');
      void reads(Color a, Color b, double want, String what) =>
          expect(contrast(a, b), greaterThanOrEqualTo(want), reason: '$id: $what');
      for (final under in [s.bg, s.surface, s.raised]) {
        reads(s.text, under, 7, 'text');
        reads(s.dim, under, 3.4, 'quiet text');
      }
      reads(s.onAccent, s.accent, 4.5, 'text on accent');
      reads(s.accent, s.bg, 3, 'accent');
      for (final k in ['red', 'black', 'green', 'blue']) {
        reads(s.color(k), s.color('card'), 3, '$k suit');
      }
      reads(s.text, s.color('felt'), 4.5, 'text on the felt');
      // Cards in a fan show only their left edge, so the suit must be there.
      expect(s.deck, isNot('letter'), reason: id);
    }
  });

  test('a theme saved before the scale still opens', () {
    final old = Skin.parse(
        'mine', '{"label":"Mine","fold":"#5C7A99","call":"#5FA777","raise":"#D4694A","felt":"#204060"}',
        base: night);
    expect(old.label, 'Mine');
    expect(hexOf(old.color('felt')), '#204060');
    expect(old.color('low'), night.color('low'));
    expect(old.own.containsKey('fold'), isFalse);
  });
}
