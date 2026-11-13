part of 'config.dart';

sealed class const ConfigFailure() { }

final class const MissingFailure(final ConfigOrigin origin, final ConfigMissingException error) extends ConfigFailure {
  @override
  String toString() => '$origin: no content';
}

final class const JsonDecodeFailure(final ConfigOrigin origin, final Object error) extends ConfigFailure {
  @override
  String toString() => '$origin: malformed JSON: ${_describe(error)}';
}

final class const LoadFailure(final ConfigOrigin origin, final Exception error) extends ConfigFailure {
  @override
  String toString() => '$origin: load failed: ${_describe(error)}';
}

/// Nothing at [path] followed by [unresolved]; [node] is the last value reached, at [path], and
/// the first segment of [unresolved] is the key or index it lacks.
final class const MissingFieldFailure(final ConfigPath path, final Config node, final ConfigPath unresolved)
    extends ConfigFailure {
  @override
  String toString() {
    final missing = switch (unresolved._path.first) {
      _KeySegment(:final key) => 'no key "$key"',
      _IndexSegment(:final index) => 'no index $index',
    };
    return '${path.atPath(unresolved).jq}: $missing at ${path.jq} ${_originsMessage(node)}';
  }
}

/// The value at [path] is not a [expected]; [found] is the node that was there. A non-empty
/// [unresolved] is the rest of the requested path that could not be followed through [found].
final class const WrongTypeFailure (final ConfigPath path,
    final Config found, final String expected,
    [ final ConfigPath unresolved = const ConfigPath.empty() ]
) extends ConfigFailure {
  @override
  String toString() => switch (unresolved.isEmpty) {
    true => '${path.jq}: expected $expected, found ${found.type} ${_originsMessage(found)}',
    false => '${path.atPath(unresolved).jq}: expected $expected at ${path.jq}, found ${found.type} ${_originsMessage(found)}',
  };
}

final class const UnsupportedKeyFailure(final ConfigOrigin origin, final String rawKey)
    extends ConfigFailure {
  @override
  String toString() => '$origin: unsupported key "$rawKey"';
}

final class const ReadFailure(final ConfigPath path, final Config node, final Exception error, final StackTrace stack)
    extends ConfigFailure {
  @override
  String toString() => '${path.jq}: invalid value: ${_describe(error)} ${_originsMessage(node)}';
}

final class const InvalidValueFailure(final ConfigPath path, final Config node, final String message)
    extends ConfigFailure {
  @override
  String toString() => '${path.jq}: $message ${_originsMessage(node)}';
}

String _originsMessage(Config node) => '[${node.origins.join(', ')}]';

String _describe(Object error) => switch (error) {
  FormatException(:final message) => message,
  _ => '$error',
};

/// Thrown by a custom source's load hook when there is no content to load.
final class const ConfigMissingException([ final String? detail ]) implements Exception {
  @override
  String toString() => 'ConfigMissingException${detail?.pipe((d) => ': $d') ?? ''}';
}

final class const ConfigException(
    final String message,
    [ final List<ConfigFailure>? errors, ]
) implements Exception {
  @override
  String toString() => switch (errors) {
    null || [] => 'ConfigException: $message',
    final failures => 'ConfigException: $message\n${failures.map((f) => '  - $f').join('\n')}',
  };
}
