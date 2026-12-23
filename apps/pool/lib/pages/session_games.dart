import 'package:material_ui/material_ui.dart';
import 'package:table_kit/table_kit.dart';

/// The games of one sitting, newest first.
class SessionGames extends StatelessWidget {
  const SessionGames(this.games, {super.key});
  final List<Map<String, Object?>> games;
  @override
  Widget build(BuildContext context) {
    final s = context.skin;
    if (games.isEmpty) {
      return Text('Games from before this version were not kept.', style: TextStyle(color: s.dim));
    }
    return Column(children: [
      for (final g in games.reversed)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(children: [
            SizedBox(width: 34, child: Text('${g['game']}', style: s.number.copyWith(color: s.dim))),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(_who(g), style: const TextStyle(fontWeight: FontWeight.w600)),
                Text('${g['ending'] ?? ''}', style: TextStyle(color: s.dim, fontSize: 13)),
              ]),
            ),
            Text('${_sum(g['shots'])} shots', style: TextStyle(color: s.dim, fontSize: 13)),
          ]),
        ),
    ]);
  }

  static int _sum(Object? v) => v is List ? v.fold<int>(0, (a, b) => a + (b as num).toInt()) : 0;

  static String _who(Map<String, Object?> g) {
    final w = g['winner'] as int? ?? -1;
    final names = (g['names'] as List?)?.cast<String?>() ?? const [];
    return w < 0 || w >= names.length ? 'No result' : '${names[w]} won';
  }
}
