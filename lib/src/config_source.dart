part of 'config.dart';

sealed class const ConfigSource(final String type, [ final String? label ]) {
  ConfigSource withOverride(ConfigSource other) =>
      _MergedSource([this, other]);

  ConfigSource withOverrides(List<ConfigSource> others) =>
      others.isEmpty ? this : _MergedSource([this, ...others]);

  ConfigSource get optional => _OptionalSource(this);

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
        Failure(:final failures) when failures.every((cf) => cf is MissingFailure) => const Success<Config?>(null),
        final res => res,
      };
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
