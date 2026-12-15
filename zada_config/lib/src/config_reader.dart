part of 'config.dart';

/// When a reader uses its default instead of reading, for [ConfigReader.withDefault] and
/// [ConfigReader.withNullableDefault]. Each mode includes the ones before it.
enum ConfigFallbackBehavior {
  /// Never: the value has to be there.
  never,

  /// When there's nothing at the path.
  whenMissing,

  /// When there's nothing at the path, or the value is `null`.
  whenNull,

  /// When there's nothing at the path, the value is `null`, or it can't be read, such as when it's the wrong type.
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

/// Reads an [A] from config.
///
/// A reader doesn't read anything by itself: it describes how to read a value, and runs when it's given a cursor,
/// through [ConfigCursor.read] or [ConfigSource.read]. Readers are built from the ones here, such as [string],
/// [integer] and [listOf], and from each other, with [map] and the other combinators.
///
/// Reading gives a [ConfigResult]: the value, or every failure found while reading it. An [Exception] thrown inside a
/// reader becomes a [ReadFailure].
final class const ConfigReader<A>._(final ConfigResult<A> Function(ConfigCursor) _read) {
  /// A reader that runs [read] on the cursor it's given. When there's nothing at the cursor, the reader fails without
  /// calling [read], unless it's wrapped in [optional], [withDefault] or the like.
  ConfigReader(ConfigResult<A> Function(ConfigCursor) read) : this._((cursor) =>
      switch (cursor) {
        _Found f => read(f),
        _Unresolved u => _unresolvedFailure(u),
      }
  );

  /// A reader that gives the result of [f], for code that returns a value rather than a [ConfigResult]. If [f]
  /// throws an [Exception], the reader fails with a [ReadFailure].
  ConfigReader.attempt(A Function(ConfigCursor) f) : this((c) => Success(f(c)));

  /// This reader, with [f] applied to the value it reads.
  ConfigReader<B> map<B>(B Function(A) f) => ConfigReader._((c) => this(c).map(f));

  /// Like [map], with the cursor as well.
  ConfigReader<B> mapWithCursor<B>(B Function(ConfigCursor, A) f) =>
      ConfigReader._((c) => this(c).map((a) => f(c, a)));

  /// This reader, then the reader [f] picks for the value it read, run at the same cursor.
  ConfigReader<B> flatMap<B>(ConfigReader<B> Function(A) f) =>
      ConfigReader._((c) => this(c).flatMap((a) => f(a)(c)));

  /// This reader, with [f] applied to the value it reads. [f] can fail, which makes it useful for validating.
  ConfigReader<B> mapResult<B>(ConfigResult<B> Function(A) f) =>
      ConfigReader._((c) => this(c).flatMap(f));

  /// Like [mapResult], with the cursor as well, so a check can fail at the value's path with [ConfigCursor.invalid]:
  ///
  /// ```dart
  /// final port = ConfigReader.integer.mapResultWithCursor((cursor, port) =>
  ///     port > 0 && port < 65536 ? Success(port) : cursor.invalid('not a valid port'));
  /// ```
  ConfigReader<B> mapResultWithCursor<B>(ConfigResult<B> Function(ConfigCursor, A) f) =>
      ConfigReader._((c) => this(c).flatMap((a) => f(c, a)));

  /// This reader, failing on a `null` in config before it runs. A `null` this reader gives for some other value is
  /// kept; see [notNull] to reject both.
  ConfigReader<A> get notNullNode => ConfigReader._((cursor) =>
      switch (cursor) {
        final c when c.isNull => _nullFailure(c),
        _ => this(cursor),
      });

  /// This reader, giving [fallback] in the cases [fallbackWhen] covers. A `null` in config reads as `null` unless
  /// [fallbackWhen] covers it. For a non-null default, use [withDefault].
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

  /// This reader, reading a `null` in config as `null`. A missing value still fails.
  ConfigReader<A?> get nullable => withNullableDefault(null, fallbackWhen: .never);

  /// This reader, reading a missing value or a `null` as `null`.
  ConfigReader<A?> get optional => withNullableDefault(null);

  /// Reads the value at [cursor]. Usually called for you, by [ConfigCursor.read] or [ConfigSource.read].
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

  /// Any value, as a config node.
  static final ConfigReader<Config> config = _nodeType<Config>(Config._typeName);

  /// A map, as a config node.
  static final ConfigReader<ConfigMap> configMap = _nodeType<ConfigMap>(ConfigMap._typeName);

  /// A list, as a config node.
  static final ConfigReader<ConfigList> configList = _nodeType<ConfigList>(ConfigList._typeName);

  /// A string, as a config node that keeps its origins.
  static final ConfigReader<ConfigScalar<String>> configString = _scalarType<String>(ConfigScalar._stringName);

  /// An int, as a config node that keeps its origins.
  static final ConfigReader<ConfigScalar<int>> configInt = _scalarType<int>(ConfigScalar._intName);

  /// A number, as a config node that keeps its origins.
  static final ConfigReader<ConfigScalar<num>> configNum = _scalarType<num>(ConfigScalar._numName);

  /// A number as a double, as a config node that keeps its origins.
  static final ConfigReader<ConfigScalar<double>> configDouble =
      _scalarType<num>(ConfigScalar._doubleName).map((cs) => ConfigScalar._(origins: cs._origins, value: cs.value.toDouble()));

  /// A bool, as a config node that keeps its origins.
  static final ConfigReader<ConfigScalar<bool>> configBool = _scalarType<bool>(ConfigScalar._boolName);

  /// A `null`, as a config node.
  static final ConfigReader<ConfigNull> configNull = _nodeType<ConfigNull>(ConfigNull._typeName);

  /// A map, as a cursor for each of its keys.
  static final ConfigReader<Map<String, ConfigCursor>> fieldCursors =
      configMap.mapWithCursor((cursor, map) => { for (final key in map._children.keys) key: cursor.at(key), });

  /// A list, as a cursor for each of its items.
  static final ConfigReader<List<ConfigCursor>> itemCursors =
      configList.mapWithCursor((cursor, list) => [ for (var i = 0; i < list._items.length; i++) cursor.atIndex(i)]);

  /// A map, as plain Dart maps, lists and values.
  static final ConfigReader<Map<String, dynamic>> rawMap = configMap.map((map) => map.raw());

  /// A list, as plain Dart maps, lists and values.
  static final ConfigReader<List<dynamic>> rawList = configList.map((list) => list.raw());

  /// A string. Other types fail rather than being converted.
  static final ConfigReader<String> string = configString.value;

  /// An int. A string like `"8080"` isn't parsed, and fails.
  static final ConfigReader<int> integer = configInt.value;

  /// A number, as a double, so `1` reads as `1.0`.
  static final ConfigReader<double> doubleReader = configDouble.value;

  /// A number, int or double.
  static final ConfigReader<num> number = configNum.value;

  /// A bool. A string like `"true"` isn't parsed, and fails.
  static final ConfigReader<bool> boolean = configBool.value;

  /// A `null`; anything else fails.
  static final ConfigReader<Null> nullReader = configNull.map((_) => null);

  /// A string, parsed with [Uri.parse].
  static final ConfigReader<Uri> uri = string.map(Uri.parse);

  /// A string decoded as JSON; a string that isn't JSON fails.
  static final ConfigReader<dynamic> json = string.json;

  /// A map, reading each entry with [f], which gives the entry's new key and value. Every failing entry is reported.
  static ConfigReader<Map<K, V>> mapFields<K, V>(ConfigResult<(K, V)> Function(String, ConfigCursor) f) =>
      fieldCursors.mapResult((fs) =>
          ConfigResult.sequence(fs.entries.map((entry) => _readPair(f)(entry.key, entry.value)))
              .map((pairs) => { for (final (k, v) in pairs) k: v,}));

  /// A list, reading each item with [f], which is given the item's index. Every failing item is reported.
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

  /// A reader that always fails with [message], at the cursor it's given.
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
  /// This reader, giving [fallback] in the cases [fallbackWhen] covers; by default, when the value is missing. A
  /// `null` that isn't covered fails.
  ConfigReader<A> withDefault(A fallback, { ConfigFallbackBehavior fallbackWhen = .whenMissing }) =>
      withNullableDefault(fallback, fallbackWhen: fallbackWhen).notNullValue;

  /// This reader, giving [fallback] when the value is missing, `null`, or can't be read. Since it hides mistakes in
  /// config, it's best kept for values where any fallback is fine.
  ConfigReader<A> orElse(A fallback) => withDefault(fallback, fallbackWhen: .whenInvalid);

  /// This reader, giving [fallback] when the value is missing or `null`.
  ConfigReader<A> ifNull(A fallback) => withDefault(fallback, fallbackWhen: .whenNull);

  /// This reader, failing on a `null` in config, and on a `null` it reads.
  ConfigReader<A> get notNull => notNullNode.notNullValue;

  /// This reader, failing when it reads `null`.
  ConfigReader<A> get notNullValue =>
      mapResultWithCursor((cursor, a) =>
          switch (a) {
            A a => Success(a),
            null => ConfigReader._nullFailure(cursor),
          });
}

extension ConfigScalarExtensions<T extends Object> on ConfigReader<ConfigScalar<T>> {
  /// The value inside the node this reads.
  ConfigReader<T> get value => map((cs) => cs.value);
}

extension ConfigStringReaderExtensions on ConfigReader<String> {
  /// The string this reads, decoded as JSON; a string that isn't JSON fails.
  ConfigReader<dynamic> get json => map(jsonDecode);
}

/// Moving around config and reading from it, for [ConfigCursor] and [Config].
///
/// The `as` methods read with one of the built-in readers, and fail when there's nothing there. The `maybe` methods
/// read the same way, but give `null` when the value is missing or `null`.
mixin _CursorNavigation {
  /// A cursor at the dotted [path] below this one, like `'server.port'`. Moving never fails: when there's nothing at
  /// [path], reading there does, unless the reader allows it.
  ConfigCursor at(String path);

  /// A cursor at item [index] of the list here.
  ConfigCursor atIndex(int index);

  /// A cursor at [path] below this one.
  ConfigCursor atPath(ConfigPath path);

  /// Reads the value here with [reader].
  ConfigResult<A> read<A>(ConfigReader<A> reader);

  /// Reads the value here with [reader], or gives `null` when it's missing or `null`.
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

  /// The map here, as a cursor for each of its keys.
  ConfigResult<Map<String, ConfigCursor>> fields() => read(ConfigReader.fieldCursors);

  /// The list here, as a cursor for each of its items.
  ConfigResult<List<ConfigCursor>> items() => read(ConfigReader.itemCursors);

  /// The result of [f]; see [ConfigReader.attempt].
  ConfigResult<A> attempt<A>(A Function(ConfigCursor) f) => read(ConfigReader.attempt(f));

  /// The map here, read with [f]; see [ConfigReader.mapFields].
  ConfigResult<Map<K, V>> mapFields<K, V>(ConfigResult<(K, V)> Function(String, ConfigCursor) f) =>
      read(ConfigReader.mapFields(f));

  /// The list here, read with [f]; see [ConfigReader.mapItems].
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

  /// A failure with [message] at this cursor's path, for rejecting a value that was read fine but isn't allowed.
  ConfigResult<Never> invalid(String message) => read(ConfigReader.invalid(message));

  /// Fails with [message] when there's a value here, and succeeds when it's missing or `null`; useful for keys that
  /// have been removed or renamed.
  ConfigResult<Null> reject(String message) => maybeRead(ConfigReader.invalid(message));
}

/// A position in config: the value at some path, or the absence of one.
///
/// Move with [at] and [atIndex], and read with [read] and a [ConfigReader], or with one of the `as` and `maybe`
/// shortcuts. Moving to a path that doesn't exist is fine; reading there fails with the path that was asked for, unless
/// the reader allows a missing value.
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

  /// Whether the value here is a `null` in config.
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
