import 'package:material_ui/material_ui.dart';
import 'package:table_kit/table_kit.dart';

import '../app.dart';

class HomePage extends StatelessWidget {
  const HomePage(this.app, {super.key});
  final App app;
  @override
  Widget build(BuildContext context) => GameHome(app, picture: const _Suits());
}

/// The four suits on four cards: the whole game in one picture.
class _Suits extends StatelessWidget {
  const _Suits();
  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final s = context.skin;
        final w = (box.maxHeight * .3).clamp(56.0, 118.0);
        return Wrap(
          alignment: WrapAlignment.center,
          spacing: w * .14,
          runSpacing: w * .14,
          children: [
            for (final row in const [[3, 2], [0, 1]])
              Row(mainAxisSize: MainAxisSize.min, children: [
                for (final (i, suit) in row.indexed)
                  Padding(
                    padding: EdgeInsets.only(left: i == 0 ? 0 : w * .14),
                    child: Container(
                      width: w,
                      height: w * s.cardRatio * .9,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: s.color('card'),
                        borderRadius: BorderRadius.circular(s.cardCorner(w)),
                        boxShadow: [
                          BoxShadow(
                              color: Colors.black
                                  .withValues(alpha: s.size('cardShadow')),
                              blurRadius: 12,
                              offset: const Offset(0, 4))
                        ],
                      ),
                      child: SuitMark(suit, w * .56),
                    ),
                  ),
              ]),
          ],
        );
      });
}
