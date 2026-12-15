import 'dart:async';
import 'dart:convert';

import 'package:collection/collection.dart';
import 'package:fast_immutable_collections/fast_immutable_collections.dart';
import 'package:zadart/zadart.dart';

import 'file_stub.dart' if (dart.library.io) 'file_io.dart';

part 'config_error.dart';
part 'config_reader.dart';
part 'config_result.dart';
part 'config_source.dart';

sealed class const Config._({ required final IList<ConfigOrigin> _origins, }) with _CursorNavigation {
  static const String _typeName = 'config';

  List<ConfigOrigin> get origins => _origins.unlockView;

  factory _empty(ConfigSource source) =>
      ConfigMap._raw(origins: [ ConfigOrigin._root(source), ], children: const {});

  Object? raw();

  Config _replacing(Config original);

  @override ConfigCursor at(String path) => cursor().at(path);

  @override ConfigCursor atIndex(int index) => cursor().atIndex(index);

  @override ConfigCursor atPath(ConfigPath path) => cursor().atPath(path);

  @override ConfigResult<A> read<A>(ConfigReader<A> reader) => cursor().read(reader);

  @override ConfigResult<A?> maybeRead<A>(ConfigReader<A> reader) => cursor().maybeRead(reader);

  ConfigCursor cursor() => ConfigCursor._for(this);

  String get type;

  Map<String, dynamic> toJson() => {
    'origins': origins,
    'type': type,
  };

  static ConfigResult<Config> _fromSource(ConfigSource source, Object? value) =>
      Config._from(ConfigOrigin._root(source), value);

  static ConfigResult<Config> _from(ConfigOrigin origin, Object? value, [ ConfigPath path = const ConfigPath.empty(), ]) =>
    switch (value) {
      final Map<String, dynamic> obj =>
          ConfigResult.sequence(obj.entries.map((entry) {
            final MapEntry(:key, :value) = entry;
            return ConfigMap._entry(key, value, origin, path);
          })).map((entries) =>
              entries.fold(<String, Config>{}, (children, entry) {
                final (key, child) = entry;
                return children..[key] = _merge(children[key], child);
              })
          ).map((children) => ConfigMap._raw(origins: [ origin ], children: children)),
      final List<dynamic> arr =>
          ConfigResult.sequence(arr.mapIndexed((i, item) =>
              _from(origin._atIndex(i), item, path.atIndex(i)))
          ).map((items) => ConfigList._raw(origins: [ origin ], items: items)),
      null => Success(ConfigNull._raw(origins: [ origin, ])),
      final v => Success(ConfigScalar._raw(origins: [ origin, ], value: v)),
    };

  static Config _merge(Config? target, Config incoming) =>
      switch((target, incoming)) {
        (null, _) => incoming,
        (final ConfigMap target, final ConfigMap incoming) => target._mergeMap(incoming),
        (final Config target, _) => incoming._replacing(target),
      };
}

final class const ConfigMap._({
  required super.origins,
  required final IMap<String, Config> _children,
}) extends Config {
  static const String _typeName = 'map';

  this : super._();

  ConfigMap._raw({ required List<ConfigOrigin> origins, required Map<String, Config> children }) :
      this._(origins: origins.lock, children: children.lock);

  @override
  ConfigMap _replacing(Config original) =>
      ConfigMap._(origins: original._origins.addAll(_origins), children: _children);

  @override
  String get type => _typeName;

  static ConfigResult<(String, Config)> _entry(String rawKey, Object? value, ConfigOrigin parent, ConfigPath path) {
    final origin = parent._atRaw(rawKey);
    ConfigResult<(String, Config)> go(List<_ConfigSegment> keys, ConfigPath path) =>
        switch (keys) {
          [ final _KeySegment key, ...final rest, ] =>
              switch (rest) {
                [] => Config._from(origin, value, path._atSegment(key)),
                _ => go(rest, path._atSegment(key)).map((chain) =>
                        ConfigMap._raw(origins: [ origin ], children: { chain.$1: chain.$2 })),
              }.map((child) => (key.key, child)),
          [ final _IndexSegment _, ..., ] => Failure.of(UnsupportedKeyFailure(origin, rawKey)),
          _ => Failure.of(UnsupportedKeyFailure(origin, rawKey)),
        };

    return go(_ConfigSegment._parse(rawKey).toList(), path);
  }

  // existing keys keep their position; new keys are appended
  ConfigMap _mergeMap(ConfigMap incoming) =>
      ConfigMap._(
        origins: _origins.addAll(incoming._origins),
        children: incoming._children.entries.fold(_children, (children, entry) =>
            children.add(entry.key, Config._merge(children[entry.key], entry.value))),
      );

  @override
  Map<String, dynamic> raw() => {
    for (final MapEntry(:key, :value) in _children.entries) key: value.raw(),
  };

  @override
  Map<String, dynamic> toJson() => {
    ...super.toJson(),
    'children': _children.unlockView,
  };
}

final class const ConfigList._({
  required super.origins,
  required final IList<Config> _items,
}) extends Config {
  static const String _typeName = 'list';

  this : super._();

  ConfigList._raw({ required List<ConfigOrigin> origins, required List<Config> items }) :
        this._(origins: origins.lock, items: items.lock);

  @override
  Config _replacing(Config original) =>
      ConfigList._(origins: original._origins.addAll(_origins), items: _items);

  @override
  String get type => _typeName;

  @override
  List<Object?> raw() => _items.map((v) => v.raw()).toList();

  @override
  Map<String, dynamic> toJson() => {
    ...super.toJson(),
    'items': _items.unlockView,
  };
}

final class const ConfigScalar<T extends Object>._({
  required super.origins, required final T value,
}) extends Config {
  static const String _stringName = 'string';
  static const String _intName = 'int';
  static const String _doubleName = 'double';
  static const String _numName = 'num';
  static const String _boolName = 'bool';

  this : super._();

  ConfigScalar._raw({ required List<ConfigOrigin> origins, required T value, }) :
        this._(origins: origins.lock, value: value);

  @override
  Config _replacing(Config original) =>
      ConfigScalar._(origins: original._origins.addAll(_origins), value: value);

  @override
  String get type => switch (value) {
      String() => _stringName,
      int() => _intName,
      num() => _numName,
      bool() => _boolName,
      final v => '${v.runtimeType}',
    };

  @override
  Object? raw() => value;

  @override
  Map<String, dynamic> toJson() => {
    ...super.toJson(),
    'value': value,
  };
}

final class const ConfigNull._({ required super.origins, }) extends Config {
  static const String _typeName = 'null';

  this : super._();

  ConfigNull._raw({ required List<ConfigOrigin> origins, }) :
        this._(origins: origins.lock);

  @override
  Config _replacing(Config original) =>
      ConfigNull._(origins: original._origins.addAll(_origins));

  @override
  String get type => _typeName;

  @override
  Object? raw() => null;
}

final class const ConfigOrigin._(final ConfigSource source, final ConfigPath trail) {
  const ConfigOrigin._root(ConfigSource source) : this._(source, const ConfigPath.empty());

  ConfigOrigin _atRaw(String raw) => ConfigOrigin._(source, trail._atRaw(raw));

  ConfigOrigin _atIndex(int index) => ConfigOrigin._(source, trail.atIndex(index));

  Map<String, dynamic> toJson() => {
    'source': source.type,
    'label': ?source.label,
    'trail': trail.jq,
  };

  // the trail as a jq path into the source document,
  // e.g. `json (local.json) at .auth.providers[0]`
  @override
  String toString() {
    final name = switch (source.label) {
      null => source.type,
      final label => '${source.type} ($label)',
    };
    return '$name at ${trail.jq}';
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
          other is ConfigOrigin &&
              source == other.source && trail == other.trail;

  @override
  int get hashCode => Object.hash(source, trail);
}

final class const ConfigPath._(final IList<_ConfigSegment> _segments) {
  const ConfigPath.empty() : this._(const IListConst([]));

  ConfigPath._of(_ConfigSegment segment) : this._(IList([ segment ]));

  ConfigPath at(String keys) => ConfigPath._(_segments.addAll(_ConfigSegment._parse(keys)));

  ConfigPath atIndex(int index) => ConfigPath._(_segments.add(_ConfigSegment._index(index)));

  ConfigPath atPath(ConfigPath path) => ConfigPath._(_segments.addAll(path._segments));

  ConfigPath _atRaw(String raw) => ConfigPath._(_segments.add(_ConfigSegment._raw(raw)));

  ConfigPath _atSegment(_ConfigSegment segment) => ConfigPath._(_segments.add(segment));

  bool get isEmpty => _segments.isEmpty;

  String get jq => switch (_segments.join()) {
    '' => '.',
    final p when p.startsWith('[') => '.$p',
    final p => p,
  };

  @override
  String toString() => jq;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
          other is ConfigPath && _segments == other._segments;

  @override
  int get hashCode => _segments.hashCode;

  List<_ConfigSegment> get _path => _segments.unlockView;
}

sealed class const _ConfigSegment._() {
  const factory _ConfigSegment._index(int index) = _IndexSegment.new;
  const factory _ConfigSegment._raw(String key) = _KeySegment.new;

  static Iterable<_ConfigSegment> _parse(String dotted) =>
      dotted.split('.').map(_KeySegment.new);
}
final class const _KeySegment(final String key) extends _ConfigSegment {
  this : super._();

  static final _identifiersOnly = RegExp(r'^[A-Za-z_][A-Za-z0-9_]*$');

  // jq syntax: `.key`, or `."key"` when it isn't a plain identifier
  @override
  String toString() => _identifiersOnly.hasMatch(key) ? '.$key' : '.${jsonEncode(key)}';

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
          other is _KeySegment && key == other.key;

  @override
  int get hashCode => key.hashCode;
}
final class const _IndexSegment(final int index) extends _ConfigSegment {
  this : super._();

  @override
  String toString() => '[$index]';

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
          other is _IndexSegment && index == other.index;

  @override
  int get hashCode => index;
}
