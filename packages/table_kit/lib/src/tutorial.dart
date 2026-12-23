import 'package:material_ui/material_ui.dart';

import 'bits.dart';
import 'skin.dart';

/// One step of a tutorial. With a [task], the player has to do it before
/// moving on; the picture says when by calling back.
class Lesson {
  const Lesson(this.title, this.text, this.picture, {this.task, this.praise});
  final String title, text;
  final Widget Function(BuildContext context, VoidCallback done) picture;
  final String? task;

  /// Shown once the task is done.
  final String? praise;
}

/// Taps through [lessons], one at a time. It can be left at any point.
class TutorialPage extends StatefulWidget {
  const TutorialPage(this.lessons, {super.key, required this.last});
  final List<Lesson> lessons;

  /// What the final button says.
  final String last;
  @override
  State<TutorialPage> createState() => _TutorialPageState();
}

class _TutorialPageState extends State<TutorialPage> {
  int _at = 0;
  final _done = <int>{};
  Lesson get _now => widget.lessons[_at];
  bool get _ready => _now.task == null || _done.contains(_at);

  void _next() {
    if (!_ready) return;
    _at == widget.lessons.length - 1
        ? Navigator.of(context).pop()
        : setState(() => _at++);
  }

  @override
  Widget build(BuildContext context) {
    final s = context.skin, n = widget.lessons.length, now = _now;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 10, 8, 4),
                  child: Row(children: [
                    Expanded(
                      child: Semantics(
                        label: 'Step ${_at + 1} of $n',
                        child: Row(children: [
                          for (var i = 0; i < n; i++)
                            Expanded(
                              child: Container(
                                height: 4,
                                margin: const EdgeInsets.only(right: 4),
                                decoration: BoxDecoration(
                                    color: i <= _at ? s.accent : s.line,
                                    borderRadius: BorderRadius.circular(2)),
                              ),
                            ),
                        ]),
                      ),
                    ),
                    TextButton(
                        onPressed: () => Navigator.of(context).pop(),
                        child: Text('Skip', style: TextStyle(color: s.dim))),
                  ]),
                ),
                Expanded(
                  child: AnimatedSwitcher(
                    duration: context.look.time(220),
                    child: SingleChildScrollView(
                      key: ValueKey(_at),
                      padding: const EdgeInsets.fromLTRB(24, 14, 24, 14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(now.title, style: s.title.copyWith(fontSize: 30)),
                          const SizedBox(height: 10),
                          Text(now.text,
                              style:
                                  const TextStyle(fontSize: 16.5, height: 1.5)),
                          const SizedBox(height: 22),
                          now.picture(
                              context, () => setState(() => _done.add(_at))),
                          if (now.task case final task?) ...[
                            const SizedBox(height: 18),
                            Semantics(
                              liveRegion: true,
                              child: Text(
                                  _done.contains(_at) ? now.praise ?? 'That is it.' : task,
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                      color: s.accent,
                                      height: 1.4,
                                      fontSize: 15.5,
                                      fontWeight: FontWeight.w700)),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 6, 20, 16),
                  child: Row(children: [
                    if (_at > 0) ...[
                      Expanded(
                          child:
                              Pill('Back', onTap: () => setState(() => _at--))),
                      const SizedBox(width: 8),
                    ],
                    Expanded(
                      flex: 2,
                      child: Pill(_at == n - 1 ? widget.last : 'Next',
                          strong: true, onTap: _ready ? _next : null),
                    ),
                  ]),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
