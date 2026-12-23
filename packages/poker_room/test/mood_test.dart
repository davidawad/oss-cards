import 'package:poker_room/poker_room.dart';
import 'package:test/test.dart';

void main() {
  test('a word on how the sitting goes', () {
    String mood(List<int> nets) => moodOf(nets, 1000);
    expect(mood([]), '');
    expect(mood([15]), '');
    expect(mood([10, 20]), 'Warming up');
    expect(mood([-5, 10, 20, 5]), 'Hot streak');
    expect(mood([10, 20, 5, 5, 5]), 'On fire');
    expect(mood([950]), 'Doubled up');
    expect(mood([-600]), 'That one hurt');
    expect(mood([-10, -10, -10, -10]), 'Cold spell');
    expect(mood(List.filled(6, -10)), 'Ice cold');
    expect(mood([600, -20]), 'Crushing it');
    expect(mood([-400, -300, 10]), 'Digging out');
    // A folded hand that cost nothing ends a streak.
    expect(mood([10, 20, 5, 0]), '');
    expect(moodOf([10], 0), '');
  });
}
