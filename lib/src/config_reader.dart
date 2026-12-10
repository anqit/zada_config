part of 'config.dart';

enum ConfigFallbackBehavior {
  never,
  /// fallback when the cursor is at a path that doesn't exist
  whenMissing,
  /// fallback when the cursor points to null (or the path doesn't exist)
  whenNull,
  /// fallback when missing, null, or on any other read failure
  whenInvalid,
  ;

  bool get fallbackOnMissing => switch (this) {
      .whenMissing || .whenNull || .whenInvalid => true,
      .never => false,
    };

  bool get fallbackOnNull => switch (this) {
      .whenNull || .whenInvalid => true,
      .never || .whenMissing => false,
    };

  bool get fallbackOnFailure => switch (this) {
      .whenInvalid => true,
      .never || .whenMissing || .whenNull => false,
    };

  bool get resolvesUnresolved => switch (this) {
      .whenMissing || .whenNull || .whenInvalid => true,
      .never => false,
    };
}

final class const ConfigReader<A>._(final ConfigResult<A> Function(ConfigCursor) _read) {
  ConfigReader(ConfigResult<A> Function(ConfigCursor) read) : this._((cursor) =>
      switch (cursor) {
        _Found f => read(f),
        _Unresolved u => _unresolvedFailure(u),
      }
  );

  ConfigReader.attempt(A Function(ConfigCursor) f) : this((c) => Success(f(c)));

  ConfigReader<B> map<B>(B Function(A) f) => ConfigReader._((c) => this(c).map(f));
  ConfigReader<B> mapWithCursor<B>(B Function(ConfigCursor, A) f) =>
      ConfigReader._((c) => this(c).map((a) => f(c, a)));
  ConfigReader<B> flatMap<B>(ConfigReader<B> Function(A) f) =>
      ConfigReader._((c) => this(c).flatMap((a) => f(a)(c)));
  ConfigReader<B> mapResult<B>(ConfigResult<B> Function(A) f) =>
      ConfigReader._((c) => this(c).flatMap(f));
  ConfigReader<B> mapResultWithCursor<B>(ConfigResult<B> Function(ConfigCursor, A) f) =>
      ConfigReader._((c) => this(c).flatMap((a) => f(c, a)));

  ConfigReader<A> get notNullNode => ConfigReader._((cursor) =>
      switch (cursor) {
        final c when c.isNull => _nullFailure(c),
        _ => this(cursor),
      });

  ConfigReader<A?> withNullableDefault(A? fallback, { ConfigFallbackBehavior fallbackWhen = .whenMissing }) =>
      ConfigReader._((cursor) =>
          switch (cursor) {
            final c when c.isNull =>
                Success(fallbackWhen.fallbackOnNull ? fallback : null),
            _MissingKey() || _Nonexistent() when fallbackWhen.fallbackOnMissing =>
                Success(fallback),
            _WrongType() when fallbackWhen.fallbackOnFailure => Success(fallback),
            final _Unresolved u when fallbackWhen.resolvesUnresolved => _unresolvedFailure(u),
            _ =>
            switch (this(cursor)) {
              Success(result: null) when fallbackWhen.fallbackOnNull => Success(fallback),
              Failure() when fallbackWhen.fallbackOnFailure => Success(fallback),
              final result => result,
            },
          });

  ConfigReader<A?> get nullable => withNullableDefault(null, fallbackWhen: .never);
  ConfigReader<A?> get optional => withNullableDefault(null);

  ConfigResult<A> call(ConfigCursor cursor) {
    try {
      return _read(cursor);
    } on Exception catch (e, stack) {
      return switch (e) {
        ConfigException(:final errors?) when errors.isNotEmpty => Failure(errors),
        _ => Failure.of(ReadFailure(cursor._path, cursor._node, e, stack)),
      };
    }
  }

  static final ConfigReader<Config> config = _nodeType<Config>(Config._typeName);
  static final ConfigReader<ConfigMap> configMap = _nodeType<ConfigMap>(ConfigMap._typeName);
  static final ConfigReader<ConfigList> configList = _nodeType<ConfigList>(ConfigList._typeName);
  static final ConfigReader<ConfigScalar<String>> configString = _scalarType<String>(ConfigScalar._stringName);
  static final ConfigReader<ConfigScalar<int>> configInt = _scalarType<int>(ConfigScalar._intName);
  static final ConfigReader<ConfigScalar<num>> configNum = _scalarType<num>(ConfigScalar._numName);
  static final ConfigReader<ConfigScalar<double>> configDouble =
      _scalarType<num>(ConfigScalar._doubleName).map((cs) => ConfigScalar._(origins: cs._origins, value: cs.value.toDouble()));
  static final ConfigReader<ConfigScalar<bool>> configBool = _scalarType<bool>(ConfigScalar._boolName);
  static final ConfigReader<ConfigNull> configNull = _nodeType<ConfigNull>(ConfigNull._typeName);

  static final ConfigReader<Map<String, ConfigCursor>> fieldCursors =
      configMap.mapWithCursor((cursor, map) => { for (final key in map._children.keys) key: cursor.at(key), });
  static final ConfigReader<List<ConfigCursor>> itemCursors =
      configList.mapWithCursor((cursor, list) => [ for (var i = 0; i < list._items.length; i++) cursor.atIndex(i)]);

  static final ConfigReader<Map<String, dynamic>> rawMap = configMap.map((map) => map.raw());
  static final ConfigReader<List<dynamic>> rawList = configList.map((list) => list.raw());
  static final ConfigReader<String> string = configString.value;
  static final ConfigReader<int> integer = configInt.value;
  static final ConfigReader<double> doubleReader = configDouble.value;
  static final ConfigReader<num> number = configNum.value;
  static final ConfigReader<bool> boolean = configBool.value;
  static final ConfigReader<Null> nullReader = configNull.map((_) => null);
  static final ConfigReader<Uri> uri = string.map(Uri.parse);
  /// A string decoded as JSON; a string that isn't JSON fails.
  static final ConfigReader<dynamic> json = string.json;

  static ConfigReader<Map<K, V>> mapFields<K, V>(ConfigResult<(K, V)> Function(String, ConfigCursor) f) =>
      fieldCursors.mapResult((fs) =>
          ConfigResult.sequence(fs.entries.map((entry) => _readPair(f)(entry.key, entry.value)))
              .map((pairs) => { for (final (k, v) in pairs) k: v,}));

  static ConfigReader<List<V>> mapItems<V>(ConfigResult<V> Function(int, ConfigCursor) f) =>
      itemCursors.mapResult((items) => ConfigResult.sequence(items.mapIndexed(_readPair(f))));

  /// Reads a list, reading each item with [item].
  static ConfigReader<List<A>> listOf<A>(ConfigReader<A> item) => mapItems((_, cursor) => cursor.read(item));

  /// Reads a list of distinct items, reading each with [item]; an item equal to an earlier one fails.
  static ConfigReader<Set<A>> setOf<A>(ConfigReader<A> item) =>
      mapItems((_, cursor) => cursor.read(item).map((value) => (cursor, value))).mapResult((items) {
        final seen = <A>{};
        return ConfigResult.sequence<A>([
          for (final (cursor, value) in items)
            seen.add(value) ? Success(value) : cursor.invalid('repeats an earlier item'),
        ]).map((_) => seen);
      });

  /// Reads a map, reading each value with [value].
  static ConfigReader<Map<String, A>> mapOf<A>(ConfigReader<A> value) =>
      mapFields((key, cursor) => cursor.read(value).map((v) => (key, v)));

  /// Reads a key with [key], and gives the matching entry of [choices].
  static ConfigReader<A> choice<K, A>(ConfigReader<K> key, Map<K, A> choices) =>
      key.mapResultWithCursor((cursor, k) => switch (choices.containsKey(k)) {
        true => Success(choices[k] as A),
        false => cursor.invalid('unknown value "$k", expected one of ${choices.keys.join(', ')}'),
      });

  /// Reads the name of one of [values].
  static ConfigReader<E> byName<E extends Enum>(List<E> values) => choice(string, values.asNameMap());

  /// Reads a map with exactly one key, which names the variant in [variants] that reads its value.
  static ConfigReader<A> tagged<A>(Map<String, ConfigReader<A>> variants) =>
      fieldCursors.mapResultWithCursor((cursor, fields) => switch (fields.entries.toList()) {
        [ MapEntry(:final key, :final value) ] => switch (variants[key]) {
          final variant? => value.read(variant),
          null => cursor.invalid('unknown variant "$key", expected one of ${variants.keys.join(', ')}'),
        },
        final entries => cursor.invalid(
          'expected exactly one of ${variants.keys.join(', ')}, '
              'found ${entries.isEmpty ? 'none' : entries.map((e) => e.key).join(', ')}',
        ),
      });

  /// Reads a map whose [key] names the variant in [variants] that reads the whole map.
  static ConfigReader<A> taggedBy<A>(String key, Map<String, ConfigReader<A>> variants) =>
      configMap.mapResultWithCursor((cursor, _) =>
          cursor.at(key).read(choice(string, variants)).flatMap((variant) => cursor.read(variant)));

  static ConfigReader<Never> invalid(String message) =>
      ConfigReader((c) => Failure.of(InvalidValueFailure(c._path, c._node, message)));

  static ConfigReader<A> _nodeType<A extends Config>(String expectedName) =>
      ConfigReader((cursor) =>
          switch (cursor) {
            _Found(:final A _node) => Success(_node),
            ConfigCursor(:final _path, :final _node) => Failure.of(WrongTypeFailure(_path, _node, expectedName)),
      });

  static ConfigReader<ConfigScalar<T>> _scalarType<T extends Object>(String expectedName) =>
      ConfigReader((cursor) =>
          switch (cursor) {
            _Found(_node: ConfigScalar(value: final T t, :final _origins)) =>
                Success(ConfigScalar<T>._(value: t, origins: _origins)),
            ConfigCursor(:final _path, :final _node) =>
                Failure.of(WrongTypeFailure(_path, _node, expectedName)),
      });

  static ConfigResult<A> Function(B, ConfigCursor) _readPair<A, B>(ConfigResult<A> Function(B, ConfigCursor) f) =>
      (b, cursor) => ConfigReader((c) => f(b, c))(cursor);

  static ConfigResult<Never> _unresolvedFailure(_Unresolved cursor) =>
      Failure.of(switch (cursor) {
        _MissingKey(:final _path, :final _node, :final _unresolved) =>
            MissingFieldFailure(_path, _node, _unresolved),
        _WrongType(:final _path, :final _node, :final _unresolved) ||
        _Nonexistent(:final _path, :final Config _node, :final _unresolved) =>
            WrongTypeFailure(
              _path,
              _node,
              _unresolved._path.first is _KeySegment ? ConfigMap._typeName : ConfigList._typeName,
              _unresolved,
            ),
      });

  static ConfigResult<Never> _nullFailure(ConfigCursor cursor) => switch (cursor) {
    final _Unresolved u => _unresolvedFailure(u),
    final c when c.isNull => Failure.of(WrongTypeFailure(c._path, c._node, 'non-null')),
    final c => Failure.of(InvalidValueFailure(c._path, c._node, 'read null')),
  };
}
extension ConfigReaderNullableDefaultExtensions<A extends Object> on ConfigReader<A?> {
  ConfigReader<A> withDefault(A fallback, { ConfigFallbackBehavior fallbackWhen = .whenMissing }) =>
      withNullableDefault(fallback, fallbackWhen: fallbackWhen).notNullValue;
  ConfigReader<A> orElse(A fallback) => withDefault(fallback, fallbackWhen: .whenInvalid);
  ConfigReader<A> ifNull(A fallback) => withDefault(fallback, fallbackWhen: .whenNull);
  ConfigReader<A> get notNull => notNullNode.notNullValue;
  ConfigReader<A> get notNullValue =>
      mapResultWithCursor((cursor, a) =>
          switch (a) {
            A a => Success(a),
            null => ConfigReader._nullFailure(cursor),
          });
}

extension ConfigScalarExtensions<T extends Object> on ConfigReader<ConfigScalar<T>> {
  ConfigReader<T> get value => map((cs) => cs.value);
}

extension ConfigStringReaderExtensions on ConfigReader<String> {
  /// The string this reads, decoded as JSON; a string that isn't JSON fails.
  ConfigReader<dynamic> get json => map(jsonDecode);
}

mixin _CursorNavigation {
  ConfigCursor at(String path);

  ConfigCursor atIndex(int index);

  ConfigCursor atPath(ConfigPath path);

  ConfigResult<A> read<A>(ConfigReader<A> reader);

  ConfigResult<A?> maybeRead<A>(ConfigReader<A> reader);

  ConfigResult<String> asString() => read(ConfigReader.string);
  ConfigResult<int> asInteger() => read(ConfigReader.integer);
  ConfigResult<double> asDouble() => read(ConfigReader.doubleReader);
  ConfigResult<num> asNumber() => read(ConfigReader.number);
  ConfigResult<bool> asBoolean() => read(ConfigReader.boolean);
  ConfigResult<Null> asNull() => read(ConfigReader.nullReader);
  ConfigResult<Map<String, dynamic>> asMap() => read(ConfigReader.rawMap);
  ConfigResult<List<dynamic>> asList() => read(ConfigReader.rawList);
  ConfigResult<Config> asConfig() => read(ConfigReader.config);
  ConfigResult<ConfigMap> asConfigMap() => read(ConfigReader.configMap);
  ConfigResult<ConfigList> asConfigList() => read(ConfigReader.configList);
  ConfigResult<Map<String, ConfigCursor>> fields() => read(ConfigReader.fieldCursors);
  ConfigResult<List<ConfigCursor>> items() => read(ConfigReader.itemCursors);
  ConfigResult<A> attempt<A>(A Function(ConfigCursor) f) => read(ConfigReader.attempt(f));

  ConfigResult<Map<K, V>> mapFields<K, V>(ConfigResult<(K, V)> Function(String, ConfigCursor) f) =>
      read(ConfigReader.mapFields(f));
  ConfigResult<List<V>> mapItems<V>(ConfigResult<V> Function(int, ConfigCursor) f) =>
      read(ConfigReader.mapItems(f));

  ConfigResult<String?> maybeString() => maybeRead(ConfigReader.string);
  ConfigResult<int?> maybeInteger() => maybeRead(ConfigReader.integer);
  ConfigResult<double?> maybeDouble() => maybeRead(ConfigReader.doubleReader);
  ConfigResult<num?> maybeNumber() => maybeRead(ConfigReader.number);
  ConfigResult<bool?> maybeBoolean() => maybeRead(ConfigReader.boolean);
  ConfigResult<Null> maybeNull() => maybeRead(ConfigReader.nullReader);
  ConfigResult<Map<String, dynamic>?> maybeMap() => maybeRead(ConfigReader.rawMap);
  ConfigResult<List<dynamic>?> maybeList() => maybeRead(ConfigReader.rawList);
  ConfigResult<Config?> maybeConfig() => maybeRead(ConfigReader.config);
  ConfigResult<ConfigMap?> maybeConfigMap() => maybeRead(ConfigReader.configMap);
  ConfigResult<ConfigList?> maybeConfigList() => maybeRead(ConfigReader.configList);
  ConfigResult<Map<String, ConfigCursor>?> maybeFields() => maybeRead(ConfigReader.fieldCursors);
  ConfigResult<List<ConfigCursor>?> maybeItems() => maybeRead(ConfigReader.itemCursors);
  ConfigResult<A?> maybeAttempt<A>(A Function(ConfigCursor) f) => maybeRead(ConfigReader.attempt(f));

  ConfigResult<Map<K, V>?> maybeMapFields<K, V>(ConfigResult<(K, V)> Function(String, ConfigCursor) f) =>
      maybeRead(ConfigReader.mapFields(f));
  ConfigResult<List<V>?> maybeMapItems<V>(ConfigResult<V> Function(int, ConfigCursor) f) =>
      maybeRead(ConfigReader.mapItems(f));

  ConfigResult<Uri> asUri() => read(ConfigReader.uri);
  ConfigResult<Uri?> maybeUri() => maybeRead(ConfigReader.uri);

  ConfigResult<Never> invalid(String message) => read(ConfigReader.invalid(message));

  // unset or null pass, set fails
  ConfigResult<Null> reject(String message) => maybeRead(ConfigReader.invalid(message));
}

sealed class const ConfigCursor() with _CursorNavigation {
  Config get _node;
  ConfigPath get _path;

  factory ConfigCursor._for(Config node) => _Found(const ConfigPath.empty(), node);

  @override ConfigCursor at(String path) =>
      _walk(_ConfigSegment._parse(path));

  @override ConfigCursor atIndex(int index) =>
      _walk([ _ConfigSegment._index(index) ]);

  @override ConfigCursor atPath(ConfigPath path) =>
      _walk(path._path);

  @override ConfigResult<A> read<A>(ConfigReader<A> reader) => reader(this);

  @override ConfigResult<A?> maybeRead<A>(ConfigReader<A> reader) => read(reader.optional);

  bool get isNull => false;

  ConfigCursor _walk(Iterable<_ConfigSegment> segments) => segments.fold(this, (c, s) => c._step(s));

  ConfigCursor _step(_ConfigSegment segment);
}
final class const _Found(@override final ConfigPath _path, @override final Config _node,)
    extends ConfigCursor {
  @override bool get isNull => switch (_node) {
    ConfigNull() => true,
    _ => super.isNull,
  };

  @override ConfigCursor _step(_ConfigSegment segment) =>
      switch ((_node, segment)) {
        (final ConfigNull n, final _) => _Nonexistent(_path, n, ConfigPath._of(segment)),
        (ConfigMap(:final _children), _KeySegment(:final key)) =>
            switch (_children[key]) {
              null => _MissingKey(_path, _node, ConfigPath._of(segment)),
              final child => _Found(_path._atSegment(segment), child),
            },
        (ConfigList(:final _items), _IndexSegment(:final index)) =>
            switch (index) {
              final i when i >= 0 && i < _items.length =>
                  _Found(_path._atSegment(segment), _items[i]),
              _ => _MissingKey(_path, _node, ConfigPath._of(segment)),
            },
        _ => _WrongType(_path, _node, ConfigPath._of(segment)),
      };

}
sealed class const _Unresolved(final ConfigPath _unresolved) extends ConfigCursor;
final class const _Nonexistent(
  @override final ConfigPath _path,
  @override final ConfigNull _node,
  super.unresolved,
) extends _Unresolved {
  @override ConfigCursor _step(_ConfigSegment segment) =>
      _Nonexistent(_path, _node, _unresolved._atSegment(segment));
}
final class const _MissingKey(
  @override final ConfigPath _path,
  @override final Config _node,
  super.unresolved,
) extends _Unresolved {
  @override ConfigCursor _step(_ConfigSegment segment) =>
      _MissingKey(_path, _node, _unresolved._atSegment(segment));
}
final class const _WrongType(
  @override final ConfigPath _path,
  @override final Config _node,
  super.unresolved,
) extends _Unresolved {
  @override ConfigCursor _step(_ConfigSegment segment) =>
      _WrongType(_path, _node, _unresolved._atSegment(segment));
}
