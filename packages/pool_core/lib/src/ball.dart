import 'dart:math';

/// One ball, as the physics sees it: where it is, how fast it moves, and how
/// it spins. [wx], [wy] roll it along the cloth, [wz] is side spin.
class Ball {
  Ball(this.id, [this.x = 0, this.y = 0]);
  final int id;
  double x, y, vx = 0, vy = 0, wx = 0, wy = 0, wz = 0;

  /// Which pocket it has dropped into, or -1 while it is on the table.
  int pocket = -1;

  /// How it is turned, as a quaternion, kept only when asked for.
  double qw = 1, qx = 0, qy = 0, qz = 0;

  bool get live => pocket < 0;
  double get speed => sqrt(vx * vx + vy * vy);
  bool get still =>
      vx == 0 && vy == 0 && wx == 0 && wy == 0 && wz == 0;

  Ball copy() => Ball(id, x, y)
    ..vx = vx
    ..vy = vy
    ..wx = wx
    ..wy = wy
    ..wz = wz
    ..pocket = pocket
    ..qw = qw
    ..qx = qx
    ..qy = qy
    ..qz = qz;

  void stop() {
    vx = vy = wx = wy = wz = 0;
  }

  /// Turns the ball by its own spin over [dt].
  void turn(double dt) {
    final h = dt / 2;
    final dw = -h * (wx * qx + wy * qy + wz * qz);
    final dx = h * (wx * qw + wy * qz - wz * qy);
    final dy = h * (wy * qw + wz * qx - wx * qz);
    final dz = h * (wz * qw + wx * qy - wy * qx);
    qw += dw;
    qx += dx;
    qy += dy;
    qz += dz;
    final n = 1 / sqrt(qw * qw + qx * qx + qy * qy + qz * qz);
    qw *= n;
    qx *= n;
    qy *= n;
    qz *= n;
  }
}
