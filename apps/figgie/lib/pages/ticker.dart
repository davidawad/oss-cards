import 'package:figgie_core/figgie_core.dart';
import 'package:figgie_room/figgie_room.dart';
import 'package:material_ui/material_ui.dart' hide Actions, Card, Key, Table;
import 'package:table_kit/table_kit.dart';

/// Short names for the suits, as on a stock ticker.
const suitCodes = ['CLB', 'DIA', 'HRT', 'SPD'];

/// Prices running along under the header: each suit's last trade, how it
/// moved, the bid and ask, and how many have traded.
class PriceTicker extends StatefulWidget {
  const PriceTicker(this.state, {super.key, required this.onTap});
  final TableState state;
  final VoidCallback onTap;
  @override
  State<PriceTicker> createState() => _PriceTickerState();
}

class _PriceTickerState extends State<PriceTicker>
    with SingleTickerProviderStateMixin {
  late final _run = AnimationController(
      vsync: this, duration: const Duration(seconds: 26));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    context.look.reduced ? _run.stop() : _run.repeat();
  }

  @override
  void didUpdateWidget(PriceTicker old) {
    super.didUpdateWidget(old);
    if (context.look.reduced) return;
    if (widget.state.paused) {
      _run.stop();
    } else if (!_run.isAnimating) {
      _run.repeat();
    }
  }

  @override
  void dispose() {
    _run.dispose();
    super.dispose();
  }

  Widget _suit(int suit) {
    final s = context.skin, v = widget.state.view!;
    final trades = [for (final e in v.trades) if (e.suit == suit) e.price];
    final last = trades.lastOrNull;
    final move = trades.length < 2 ? 0 : last! - trades[trades.length - 2];
    final color = move > 0
        ? s.color('high')
        : move < 0
            ? s.color('low')
            : s.dim;
    final bid = v.bids[suit]?.price, ask = v.offers[suit]?.price;
    final quiet = TextStyle(fontSize: 11.5, color: s.dim);
    return Semantics(
      label: '${suitNames[suit]}, last ${last ?? 'not traded'}',
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 13),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          SuitMark(suit, 12,
              color: suit == 0 || suit == 3 ? s.text : s.color('red')),
          const SizedBox(width: 5),
          Text(suitCodes[suit],
              textScaler: TextScaler.noScaling,
              style: s.number.copyWith(fontSize: 12.5, letterSpacing: .6)),
          const SizedBox(width: 7),
          Text(last == null ? '–' : '$last',
              textScaler: TextScaler.noScaling,
              style: s.number.copyWith(fontSize: 13.5, color: color)),
          if (move != 0) ...[
            Icon(move > 0 ? Icons.arrow_drop_up : Icons.arrow_drop_down,
                size: 18, color: color),
            Text('${move.abs()}',
                textScaler: TextScaler.noScaling,
                style: s.number.copyWith(fontSize: 11, color: color)),
          ],
          const SizedBox(width: 7),
          Text('${bid ?? '–'} / ${ask ?? '–'}',
              textScaler: TextScaler.noScaling, style: quiet),
          if (trades.isNotEmpty)
            Text('   vol ${trades.length}',
                textScaler: TextScaler.noScaling, style: quiet),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = context.skin;
    final strip = Row(mainAxisSize: MainAxisSize.min, children: [
      for (final suit in const [3, 0, 2, 1]) _suit(suit),
    ]);
    return InkWell(
      onTap: widget.onTap,
      child: Container(
        height: 27,
        width: double.infinity,
        decoration: BoxDecoration(
            color: s.surface, border: Border(bottom: BorderSide(color: s.line))),
        child: context.look.reduced
            ? FittedBox(child: strip)
            : ClipRect(
                child: OverflowBox(
                  maxWidth: double.infinity,
                  alignment: Alignment.centerLeft,
                  child: AnimatedBuilder(
                    animation: _run,
                    // Three copies side by side move by one, without a seam.
                    builder: (_, child) => FractionalTranslation(
                        translation: Offset(-_run.value / 3, 0), child: child),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      strip, ExcludeSemantics(child: strip), //
                      ExcludeSemantics(child: strip),
                    ]),
                  ),
                ),
              ),
      ),
    );
  }
}
