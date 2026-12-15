part of 'config.dart';

sealed class const ConfigSource(final String type, [ final String? label ]) {
  ConfigSource withOverride(ConfigSource other) =>
      _MergedSource([this, other]);

  ConfigSource withOverrides(List<ConfigSource> others) =>
      others.isEmpty ? this : _MergedSource([this, ...others]);

  ConfigSource get optional => _OptionalSource(this);

  /// Uses [other] when this source fails or contributes nothing; when both fail, reports the failures of both.
  ConfigSource orElse(ConfigSource other) => _FallbackSource(this, other);

  /// The subtree at the dotted [path]; see [atPath].
  ConfigSource at(String path) => atPath(const ConfigPath.empty().at(path));

  /// The item at [index] of a list; see [atPath].
  ConfigSource atIndex(int index) => atPath(const ConfigPath.empty().atIndex(index));

  /// The subtree at [path], read as a source of its own; a missing subtree is missing content, skipped by [optional].
  ConfigSource atPath(ConfigPath path) => _SubtreeSource(this, path);

  // null = this source contributed nothing (e.g. a missing optional layer)
  Future<ConfigResult<Config?>> _load();

  Future<ConfigResult<Config>> config() async =>
      (await _load()).map((config) => config ?? Config._empty(this));

  Future<ConfigResult<A>> read<A>(ConfigReader<A> reader) =>
    config().then((cr) => cr.flatMap((config) => config.read(reader)));

  Future<A> readOrThrow<A>(ConfigReader<A> reader) =>
      read(reader).then((cr) => cr.getOrThrow);

  static ConfigSource fromJson(String json, [ String? label ]) =>
      _JsonConfigSource(json, label);

  static ConfigSource fromMap(Map<String, dynamic> map, [ String? label ]) =>
      _MapConfigSource(map, label);

  /// The JSON file at [path], read each time the source is loaded.
  ///
  /// A file that doesn't exist has no content, so [optional] skips it and a required one fails with a
  /// [MissingFailure]. A file that can't be read fails with a [LoadFailure], and one that isn't valid JSON with a
  /// [JsonDecodeFailure]. Files are read with `dart:io`, so on the web every file fails with a [LoadFailure].
  static ConfigSource fromJsonFile(String path, [ String? label ]) =>
      _JsonFileConfigSource(path, label);

  /// The variables of [environment] named by [bindings], each bound to its dotted config path, like
  /// `{ 'server.port': 'PORT' }`. A variable that isn't set is left out, so an earlier layer keeps its value. A value
  /// is parsed as JSON, so `8080` is a number, `true` a bool and `"8080"` (with quotes) a string; text that isn't
  /// JSON, like `example.com`, stays a string. Pass `Platform.environment` from `dart:io`, or any map, such as one
  /// built from compile-time defines.
  static ConfigSource fromEnvironment(
    Map<String, String> environment,
    Map<String, String> bindings, [
    String? label,
  ]) => _EnvironmentSource(environment, bindings, label);
}

/// Extend to supply config as decoded data: a `Map<String, …>`, `List`, `String`, `num`, `bool` or `null`.
///
/// Throw [ConfigMissingException] from [loadRaw] when there is no content; any other [Exception]
/// is reported as a [LoadFailure]. [Error]s are not caught.
abstract base class const RawConfigSource(super.type, [ super.label ]) extends ConfigSource {
  FutureOr<Object?> loadRaw();

  ConfigFailure _failureFor(Exception e) => switch (e) {
    final ConfigMissingException missing => MissingFailure(ConfigOrigin._root(this), missing),
    _ => LoadFailure(ConfigOrigin._root(this), e),
  };

  @override
  Future<ConfigResult<Config?>> _load() async {
    final Object? raw;
    try {
      raw = await loadRaw();
    } on Exception catch (e) {
      return Failure.of(_failureFor(e));
    }
    return Config._fromSource(this, raw);
  }
}

/// Extend to supply config as JSON text; malformed text is reported as a [JsonDecodeFailure].
abstract base class const JsonTextConfigSource(super.type, [ super.label ]) extends RawConfigSource {
  FutureOr<String> loadJson();

  @override
  Future<Object?> loadRaw() async => jsonDecode(await loadJson());

  @override
  ConfigFailure _failureFor(Exception e) => switch (e) {
    final FormatException malformed => JsonDecodeFailure(ConfigOrigin._root(this), malformed),
    _ => super._failureFor(e),
  };
}

class const _MergedSource(final List<ConfigSource> _sources) extends ConfigSource {
  this : super('merged');

  @override
  String get label =>
      _sources.map((s) => s.label ?? s.type).join(', '); // .filter((l) => l.isNotEmpty) ?? type;

  @override
  Future<ConfigResult<Config?>> _load() async =>
      ConfigResult.sequence(await Future.wait(_sources.map((s) => s._load())))
          .map((layers) => layers.nonNulls.fold<Config?>(null, Config._merge));
}

class const _OptionalSource(final ConfigSource _source) extends ConfigSource {
  this : super('optional');

  @override
  ConfigSource get optional => this;

  @override
  String? get label => _source.label ?? _source.type;

  @override
  Future<ConfigResult<Config?>> _load() async =>
      switch (await _source._load()) {
        Failure(:final failures) when failures.every(_isMissing) => const Success<Config?>(null),
        final res => res,
      };

  static bool _isMissing(ConfigFailure failure) => failure is MissingFailure || failure is MissingFieldFailure;
}

class const _FallbackSource(final ConfigSource _source, final ConfigSource _fallback) extends ConfigSource {
  this : super('fallback');

  @override
  String get label => '${_source.label ?? _source.type} or else ${_fallback.label ?? _fallback.type}';

  @override
  Future<ConfigResult<Config?>> _load() async =>
      switch (await _source._load()) {
        Success(result: null) => _fallback._load(),
        Failure(:final failures) => switch (await _fallback._load()) {
          Failure(failures: final fallbackFailures) => Failure([ ...failures, ...fallbackFailures ]),
          final res => res,
        },
        final res => res,
      };
}

class const _SubtreeSource(final ConfigSource _source, final ConfigPath _path) extends ConfigSource {
  this : super('subtree');

  @override
  String get label => '${_source.label ?? _source.type} at $_path';

  /// The subtree at [path] below this one, read from the same source, so failures give the whole path.
  @override
  ConfigSource atPath(ConfigPath path) => _SubtreeSource(_source, _path.atPath(path));

  @override
  Future<ConfigResult<Config?>> _load() async =>
      (await _source._load()).flatMap((config) => switch (config) {
        final config? => config.atPath(_path).read(ConfigReader.config),
        null => const Success(null),
      });
}

final class const _JsonConfigSource(final String _json, [ String? label ]) extends JsonTextConfigSource {
  this : super('json', label);

  @override
  String loadJson() => _json;
}

final class const _MapConfigSource(final Map<String, dynamic> _raw, [ String? label ]) extends RawConfigSource {
  this : super('map', label);

  @override
  Object? loadRaw() => _raw;
}

final class const _JsonFileConfigSource(final String _path, [ String? label ]) extends JsonTextConfigSource {
  this : super('json file', label ?? _path);

  @override
  Future<String> loadJson() => readFile(_path);
}

/// The variables of [_environment] named by [_bindings], by config path; each value's origin is its variable.
final class const _EnvironmentSource(
  final Map<String, String> _environment,
  final Map<String, String> _bindings, [
  String? label,
]) extends ConfigSource {
  this : super('environment', label);

  @override
  Future<ConfigResult<Config?>> _load() async {
    final root = ConfigOrigin._root(this);
    return ConfigResult.sequence([
      for (final MapEntry(key: path, value: variable) in _bindings.entries)
        if (_environment[variable] case final value?)
          Config._from(root._atRaw(variable), _parsed(value), const ConfigPath.empty().at(path)).map((leaf) =>
              path.split('.').reversed.fold(leaf, (child, key) => ConfigMap._raw(origins: [ root ], children: { key: child }))),
    ]).map((configs) => configs.fold<Config?>(null, Config._merge));
  }

  /// [text] parsed as a JSON value, or else kept as a string.
  static Object? _parsed(String text) {
    try {
      return jsonDecode(text);
    } on FormatException {
      return text;
    }
  }
}
