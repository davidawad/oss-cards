import 'package:material_ui/material_ui.dart' hide Card;
import 'package:poker_core/poker_core.dart';
import 'package:table_kit/table_kit.dart';

import '../app.dart';

class HomePage extends StatelessWidget {
  const HomePage(this.app, {super.key});
  final App app;
  @override
  Widget build(BuildContext context) => GameHome(app, picture: const _Fan());
}

class _Fan extends StatelessWidget {
  const _Fan();
  @override
  Widget build(BuildContext context) {
    final cards = parseCards('AsKhQdJcTs');
    return LayoutBuilder(builder: (context, box) {
      final w = (box.maxHeight * .42).clamp(60.0, 124.0);
      return SizedBox(
        width: w * 2.9,
        height: w * 2,
        child: Stack(alignment: Alignment.bottomCenter, children: [
          for (final (i, c) in cards.indexed)
            Transform.rotate(
              angle: (i - 2) * .2,
              alignment: const Alignment(0, 1.9),
              child: DealtCard(c,
                  key: ValueKey(i),
                  width: w,
                  flipIn: true,
                  delay: 120 + i * 80,
                  from: const Offset(0, .8)),
            ),
        ]),
      );
    });
  }
}
