import 'package:material_ui/material_ui.dart' hide Key;
import 'package:poker_room/poker_room.dart';
import 'package:table_kit/table_kit.dart';

import '../app.dart';
import 'charts_view.dart';
import 'hands_view.dart';

/// Charts and hand rankings on their own screen, with no game needed.
class ChartsPage extends StatefulWidget {
  const ChartsPage(this.app, {super.key, this.hands = false, this.state});
  final App app;

  /// Opens on what beats what, marking what the player holds in [state].
  final bool hands;
  final TableState? state;
  @override
  State<ChartsPage> createState() => _ChartsPageState();
}

class _ChartsPageState extends State<ChartsPage> {
  late bool _hands = widget.hands;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: widget.app,
        builder: (context, _) {
          final s = context.skin;
          return Scaffold(
            appBar: AppBar(
                backgroundColor: s.bg,
                title: Text('Charts', style: s.title.copyWith(fontSize: 22))),
            body: ListView(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 40),
              children: [
                Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 640),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Wrap(spacing: 8, runSpacing: 8, children: [
                          Tag('Before the flop',
                              on: !_hands,
                              onTap: () => setState(() => _hands = false)),
                          Tag('Hands',
                              on: _hands,
                              onTap: () => setState(() => _hands = true)),
                        ]),
                        const SizedBox(height: 20),
                        if (_hands)
                          HandsView(
                              widget.state?.view?.rules.variant ??
                                  widget.app.config.variant,
                              state: widget.state)
                        else
                          const ChartsView(),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      );
}
