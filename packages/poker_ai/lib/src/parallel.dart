part of 'solver.dart';

typedef _Task = ({
  int iteration,
  int player,
  int mode,
  bool bent,
  List<(int, Float64List, Float64List)> asks
});

/// Solves on several cores. The street being solved stays here; each worker
/// owns its own share of the next cards, so nothing is shared or locked.
class ParallelSolver {
  ParallelSolver._(this._trunk, this._workers);

  static Future<ParallelSolver> start(
    Spot spot, {
    Algorithm algorithm = Algorithm.dcfr,
    Discount discount = const Discount(),
    int workers = 4,
  }) async {
    if (spot.board.length == 5 || workers <= 1) {
      return ParallelSolver._(
          Solver(spot, algorithm: algorithm, discount: discount), const []);
    }
    return ParallelSolver._(
      Solver._trunk(spot, algorithm, discount),
      await Future.wait([
        for (var w = 0; w < workers; w++)
          _Worker.spawn((spot, algorithm, discount, w, workers))
      ]),
    );
  }

  final Solver _trunk;
  final List<_Worker> _workers;
  int get iterations => _trunk.iterations;
  int get nodes =>
      _trunk.nodes + _workers.fold(0, (s, w) => s + w.nodes - _trunk.nodes);

  Future<void> _walk(_Node from, int p, Float64List mine, Float64List opp,
      Float64List out, int mode) async {
    if (_workers.isEmpty) {
      _trunk._walk(from, p, mine, opp, out, 0, mode);
      return;
    }
    final asks = _trunk._asks = [];
    _trunk._walk(from, p, mine, opp, out, 0, mode == 0 ? 3 : mode);
    _trunk._asks = null;
    // Averaging has already happened here; only the workers still owe it.
    final once = mode >= 5;
    final sums = {for (final a in asks) a.$1: Float64List(out.length)};
    if (asks.isNotEmpty) {
      final task =
          (iteration: iterations, player: p, mode: mode, bent: _trunk._bent, asks: asks);
      for (final part in await Future.wait(_workers.map((w) => w.ask(task)))) {
        for (final (i, a) in asks.indexed) {
          final sum = sums[a.$1]!, add = part[i];
          for (var h = 0; h < sum.length; h++) {
            sum[h] += add[h];
          }
        }
      }
    }
    if (once) return;
    _trunk._answers = sums;
    _trunk._walk(from, p, mine, opp, out, 0, mode);
    _trunk._answers = null;
  }

  Future<void> run(int n) async {
    if (_workers.isEmpty) return _trunk.run(n);
    for (var k = 0; k < n; k++) {
      _trunk._schedule(++_trunk.iterations);
      for (var p = 0; p < 2; p++) {
        for (final mode in _trunk._modes) {
          await _walk(_trunk._root, p, _trunk._weight[p], _trunk._weight[1 - p],
              _trunk._rootOut(p), mode);
        }
      }
    }
  }

  Future<double> _value(int p, int mode) async {
    final out = Float64List(_trunk.hands[p].length);
    await _walk(_trunk._root, p, _trunk._weight[p], _trunk._weight[1 - p], out,
        mode);
    var s = 0.0;
    for (var i = 0; i < out.length; i++) {
      s += out[i] * _trunk._weight[p][i];
    }
    return s / _trunk._pairs;
  }

  Future<double> ev(int p) => _value(p, 1);
  Future<double> exploitability() async =>
      (await _value(0, 2) + await _value(1, 2)) / 2 / _trunk.spot.size;

  /// See [Solver.adapt].
  Future<double> adapt() async {
    final hero = 1 - _trunk.spot.exploit!;
    _trunk._bent = true;
    final before = await _value(hero, 1);
    final best = await _value(hero, 4);
    await _value(hero, 6);
    return (best - before) / _trunk.spot.size;
  }

  /// Runs until [target] (fraction of pot), [budget], or [onProgress]
  /// returns false. Returns the measured error.
  Future<double> solve({
    double target = 0.005,
    Duration budget = const Duration(seconds: 5),
    int maxIterations = 5000,
    bool Function(int iterations, double error)? onProgress,
  }) async {
    final clock = Stopwatch()..start();
    var e = double.infinity;
    while (iterations < maxIterations && clock.elapsed < budget) {
      await run(min(10, maxIterations - iterations));
      e = await exploitability();
      if (e <= target || !(onProgress?.call(iterations, e) ?? true)) break;
    }
    return e;
  }

  Future<Strategy> strategy() async {
    final (node, reach) = _trunk._descend();
    final p = node.player;
    final evs = <Float64List>[];
    for (final kid in node.kids) {
      final out = Float64List(_trunk.hands[p].length);
      await _walk(kid, p, reach[p], reach[1 - p], out, 1);
      evs.add(out);
    }
    return _trunk._report(node, reach, evs);
  }

  void close() {
    for (final w in _workers) {
      w.stop();
    }
  }
}

class _Worker {
  _Worker(this._isolate, this._port, this._replies, this.nodes);
  final Isolate _isolate;
  final SendPort _port;
  final StreamIterator<Object?> _replies;
  final int nodes;

  static Future<_Worker> spawn(
      (Spot, Algorithm, Discount, int, int) job) async {
    final inbox = ReceivePort();
    final isolate = await Isolate.spawn(_main, (inbox.sendPort, job),
        onError: inbox.sendPort);
    final replies = StreamIterator<Object?>(inbox);
    await replies.moveNext();
    final (port, nodes) = _check<(SendPort, int)>(replies.current);
    return _Worker(isolate, port, replies, nodes);
  }

  static T _check<T>(Object? reply) => reply is T
      ? reply
      : throw StateError('solver worker failed: $reply');

  Future<List<Float64List>> ask(_Task task) async {
    _port.send(task);
    if (!await _replies.moveNext()) throw StateError('solver worker stopped');
    return _check<List<Float64List>>(_replies.current);
  }

  void stop() {
    _isolate.kill(priority: Isolate.immediate);
    _replies.cancel();
  }

  static void _main((SendPort, (Spot, Algorithm, Discount, int, int)) start) {
    final (reply, (spot, algorithm, discount, part, of)) = start;
    final solver = Solver._part(spot, algorithm, discount, part, of);
    final inbox = ReceivePort();
    reply.send((inbox.sendPort, solver.nodes));
    inbox.listen((message) {
      final task = message as _Task;
      solver
        .._bent = task.bent
        .._schedule(max(1, task.iteration));
      reply.send([
        for (final (chance, mine, opp) in task.asks)
          () {
            final out = Float64List(mine.length);
            solver._chance(solver._chances[chance], task.player, mine, opp, out,
                0, task.mode);
            return out;
          }()
      ]);
    });
  }
}
