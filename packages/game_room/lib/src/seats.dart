/// Who plays a seat: a person on this device, a CPU, or a joined guest.
enum SeatKind { human, cpu, remote }

/// Someone sitting down.
class SeatPlan {
  const SeatPlan(this.name, this.kind,
      {this.settings = const {}, this.avatar = '', this.chip = ''});
  final String name;
  final SeatKind kind;

  /// CPU only: `cpu.*` settings that differ from the table's.
  final Map<String, Object?> settings;

  /// How this player looks, as short codes. Empty lets each viewer make one up
  /// from the name.
  final String avatar, chip;

  /// The same seat passed to a CPU.
  SeatPlan get asCpu =>
      SeatPlan(name, SeatKind.cpu, avatar: avatar, chip: chip);

  Map<String, Object?> toJson() => {
        'name': name,
        'kind': kind.name,
        'settings': settings,
        'avatar': avatar,
        'chip': chip,
      };
  factory SeatPlan.fromJson(Map<String, Object?> j) => SeatPlan(
      j['name'] as String, SeatKind.values.byName(j['kind'] as String),
      settings: (j['settings'] as Map? ?? const {}).cast(),
      avatar: j['avatar'] as String? ?? '',
      chip: j['chip'] as String? ?? '');
}

/// What a chair is set up for: a CPU, a guest from another device, or a
/// second person sharing this one.
enum ChairKind { cpu, open, shared }

/// One chair in the saved line-up. An empty name, avatar or chip is made up.
class Chair {
  const Chair(
      {this.kind = ChairKind.cpu,
      this.name = '',
      this.avatar = '',
      this.chip = '',
      this.settings = const {}});
  final ChairKind kind;
  final String name, avatar, chip;
  final Map<String, Object?> settings;
  bool get open => kind == ChairKind.open;

  Chair copy(
          {ChairKind? kind,
          String? name,
          String? avatar,
          String? chip,
          Map<String, Object?>? settings}) =>
      Chair(
          kind: kind ?? this.kind,
          name: name ?? this.name,
          avatar: avatar ?? this.avatar,
          chip: chip ?? this.chip,
          settings: settings ?? this.settings);

  Map<String, Object?> toJson() => {
        'kind': kind.name,
        'name': name,
        'avatar': avatar,
        'chip': chip,
        'settings': settings,
      };
  factory Chair.fromJson(Map<String, Object?> j) {
    String text(String k) => j[k] is String ? j[k] as String : '';
    return Chair(
        // Line-ups saved before shared chairs only said if they were open.
        kind: ChairKind.values.asNameMap()[j['kind']] ??
            (j['open'] == true ? ChairKind.open : ChairKind.cpu),
        name: text('name'),
        avatar: text('avatar'),
        chip: text('chip'),
        settings: (j['settings'] as Map? ?? const {}).cast());
  }
}
