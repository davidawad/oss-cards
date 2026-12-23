/// Configuration as typed data: every tunable is one [Key] with a type, a
/// range, a default and a doc. Packs flip subsets. Nothing else holds a default.
library;

sealed class Kind {
  const Kind();

  /// Returns the normalised value, or throws [FormatException].
  Object parse(Object? value);
  Map<String, Object?> schema();
}

class BoolKind extends Kind {
  const BoolKind();
  @override
  Object parse(Object? v) => switch (v) {
        final bool b => b,
        'true' => true,
        'false' => false,
        _ => throw FormatException('want true or false, got $v'),
      };
  @override
  Map<String, Object?> schema() => {'type': 'boolean'};
}

class IntKind extends Kind {
  const IntKind(this.min, this.max);
  final int min, max;
  @override
  Object parse(Object? v) {
    final n = v is int ? v : v is String ? int.tryParse(v) : null;
    if (n == null || n < min || n > max) {
      throw FormatException('want a whole number from $min to $max, got $v');
    }
    return n;
  }

  @override
  Map<String, Object?> schema() =>
      {'type': 'integer', 'minimum': min, 'maximum': max};
}

class NumKind extends Kind {
  const NumKind(this.min, this.max);
  final double min, max;
  @override
  Object parse(Object? v) {
    final n = v is num ? v.toDouble() : v is String ? double.tryParse(v) : null;
    if (n == null || !n.isFinite || n < min || n > max) {
      throw FormatException('want a number from $min to $max, got $v');
    }
    return n;
  }

  @override
  Map<String, Object?> schema() =>
      {'type': 'number', 'minimum': min, 'maximum': max};
}

class TextKind extends Kind {
  const TextKind({this.maxLength = 200});
  final int maxLength;
  @override
  Object parse(Object? v) => v is String && v.length <= maxLength
      ? v
      : throw FormatException('want text up to $maxLength characters, got $v');
  @override
  Map<String, Object?> schema() => {'type': 'string', 'maxLength': maxLength};
}

class ChoiceKind extends Kind {
  const ChoiceKind(this.options);

  /// value -> label
  final Map<String, String> options;
  @override
  Object parse(Object? v) => options.containsKey(v)
      ? v!
      : throw FormatException('want one of ${options.keys.join(', ')}, got $v');
  @override
  Map<String, Object?> schema() => {'enum': options.keys.toList()};
}

/// A list of numbers, e.g. bet sizes as fractions of the pot.
class NumsKind extends Kind {
  const NumsKind(this.min, this.max, {this.maxItems = 8});
  final double min, max;
  final int maxItems;
  @override
  Object parse(Object? v) {
    final items = v is String
        ? [for (final s in v.split(',')) if (s.trim().isNotEmpty) s.trim()]
        : v is List
            ? v
            : throw FormatException('want a list of numbers, got $v');
    if (items.length > maxItems) {
      throw FormatException('at most $maxItems values');
    }
    return List<double>.unmodifiable(
        items.map((x) => NumKind(min, max).parse(x) as double));
  }

  @override
  Map<String, Object?> schema() => {
        'type': 'array',
        'maxItems': maxItems,
        'items': NumKind(min, max).schema(),
      };
}

/// How deep in the settings a key sits. The app shows [basic] first.
enum Depth { basic, advanced, expert }

class Key {
  const Key(this.path, this.kind, this.fallback, this.label, this.doc,
      {this.depth = Depth.basic});

  /// "section.name"
  final String path;
  final Kind kind;
  final Object fallback;
  final String label, doc;
  final Depth depth;
  String get section => path.substring(0, path.indexOf('.'));
}

class Pack {
  const Pack(this.id, this.label, this.doc, this.values);
  final String id, label, doc;
  final Map<String, Object> values;
}

class ConfigError implements Exception {
  ConfigError(this.problems);
  final List<String> problems;
  @override
  String toString() => problems.join('\n');
}

/// The key table of one app, checked when built.
class Schema {
  Schema(List<Key> keys, {this.packs = const [], this.sections = const {}})
      : keys = {for (final k in keys) k.path: k} {
    if (this.keys.length != keys.length) {
      throw ConfigError(['a key is declared twice']);
    }
    final bad = <String>[];
    for (final k in keys) {
      try {
        k.kind.parse(k.fallback);
      } on FormatException catch (e) {
        bad.add('${k.path}: default: ${e.message}');
      }
    }
    for (final p in packs) {
      bad.addAll(check(p.values).map((m) => 'pack ${p.id}: $m'));
    }
    if (bad.isNotEmpty) throw ConfigError(bad);
  }

  final Map<String, Key> keys;
  final List<Pack> packs;

  /// section id -> label, in display order.
  final Map<String, String> sections;

  Pack? pack(String id) => packs.where((p) => p.id == id).firstOrNull;

  /// Every problem in [values]; empty when all are valid.
  List<String> check(Map<String, Object?> values) => [
        for (final MapEntry(key: path, :value) in values.entries)
          if (keys[path] case final k?)
            ...switch (_try(k, value)) { final m? => ['$path: $m'], _ => [] }
          else
            '$path: no such setting${_near(path)}'
      ];

  static String? _try(Key k, Object? v) {
    try {
      k.kind.parse(v);
      return null;
    } on FormatException catch (e) {
      return e.message;
    }
  }

  String _near(String path) {
    final tail = path.split('.').last;
    final hit = keys.keys.where((k) => k.split('.').last == tail).firstOrNull;
    return hit == null ? '' : ' (did you mean $hit?)';
  }

  /// JSON Schema, for editors and agents.
  Map<String, Object?> toJsonSchema() => {
        r'$schema': 'https://json-schema.org/draft/2020-12/schema',
        'type': 'object',
        'additionalProperties': false,
        'properties': {
          for (final k in keys.values)
            k.path: {
              ...k.kind.schema(),
              'default': k.fallback,
              'title': k.label,
              'description': k.doc,
              'x-depth': k.depth.name,
            }
        },
      };
}

/// Where a resolved value came from.
enum Origin { fallback, pack, user }

/// An immutable resolved configuration: defaults, then one pack, then the
/// user's own values. Changing pack never leaves the old pack's values behind.
class Config {
  Config(this.schema, {this.pack = '', Map<String, Object?> user = const {}})
      : user = Map.unmodifiable({
          for (final e in user.entries)
            if (schema.keys[e.key] case final k?) e.key: k.kind.parse(e.value)
        }) {
    final bad = [
      ...schema.check(user),
      if (pack.isNotEmpty && schema.pack(pack) == null) 'no pack "$pack"',
    ];
    if (bad.isNotEmpty) throw ConfigError(bad);
  }

  /// Reads a saved file. Bad entries are dropped and reported, never fatal:
  /// one stale setting must not stop the game from opening.
  static (Config, List<String>) load(Schema schema, Object? json) {
    if (json is! Map) return (Config(schema), ['settings file is not an object']);
    final problems = <String>[];
    final raw = json['user'];
    final user = <String, Object?>{};
    if (raw is Map) {
      for (final e in raw.entries) {
        final bad = schema.check({'${e.key}': e.value});
        bad.isEmpty ? user['${e.key}'] = e.value : problems.addAll(bad);
      }
    }
    var pack = json['pack'] is String ? json['pack'] as String : '';
    if (pack.isNotEmpty && schema.pack(pack) == null) {
      problems.add('no pack "$pack"');
      pack = '';
    }
    return (Config(schema, pack: pack, user: user), problems);
  }

  final Schema schema;
  final String pack;
  final Map<String, Object> user;

  (Object, Origin) explain(String path) {
    final k = schema.keys[path];
    if (k == null) {
      throw ConfigError(['$path: no such setting${schema._near(path)}']);
    }
    if (user[path] case final v?) return (v, Origin.user);
    if (schema.pack(pack)?.values[path] case final v?) {
      return (k.kind.parse(v), Origin.pack);
    }
    return (k.kind.parse(k.fallback), Origin.fallback);
  }

  Object operator [](String path) => explain(path).$1;
  T get<T>(String path) => this[path] as T;

  Config set(String path, Object? value) =>
      Config(schema, pack: pack, user: {...user, path: value});
  Config reset(String path) =>
      Config(schema, pack: pack, user: {...user}..remove(path));
  Config withPack(String id) => Config(schema, pack: id, user: user);

  Map<String, Object?> toJson() => {'pack': pack, 'user': user};
  Map<String, Object> resolved() =>
      {for (final k in schema.keys.keys) k: this[k]};
}
