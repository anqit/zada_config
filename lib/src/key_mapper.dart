/// A rule for `@ConfigSchema(rename:)` that rewrites a Dart name: one of the built-in cases, any top-level or static
/// function with [KeyMapper.of], or several rules in turn with [KeyMapper.chain]. A mapper can be called like a
/// function.
///
/// The built-in cases split a name into words at each `_`, `-` or space, before a capital that follows a lowercase
/// letter or digit, and before the last capital of a run that a lowercase letter follows: `serverClientId` is server,
/// client, id; `httpURL` is http, url; `URLParser` is url, parser.
sealed class const KeyMapper() {
  /// `serverClientId`
  static const KeyMapper camel = KeyMapper.of(_camel);

  /// `ServerClientId`
  static const KeyMapper pascal = KeyMapper.of(_pascal);

  /// `server_client_id`
  static const KeyMapper snake = KeyMapper.of(_snake);

  /// `server-client-id`
  static const KeyMapper kebab = KeyMapper.of(_kebab);

  /// `SERVER_CLIENT_ID`
  static const KeyMapper screamingSnake = KeyMapper.chain([ snake, upper ]);

  /// The whole name in uppercase, without splitting it.
  static const KeyMapper upper = KeyMapper.of(_upper);

  /// The whole name in lowercase, without splitting it.
  static const KeyMapper lower = KeyMapper.of(_lower);

  /// The mapper [rule] gives.
  const factory KeyMapper.of(String Function(String) rule) = _Rule;

  /// Each of [steps] in turn, each rewriting what the one before it gave.
  const factory KeyMapper.chain(List<KeyMapper> steps) = _Chain;

  /// [name], rewritten.
  String call(String name);

  /// This mapper, then [next]; for code, since an annotation needs [KeyMapper.chain].
  KeyMapper then(KeyMapper next) => KeyMapper.chain([ this, next ]);
}

final class const _Rule(final String Function(String) rule) extends KeyMapper {
  @override
  String call(String name) => rule(name);
}

final class const _Chain(final List<KeyMapper> steps) extends KeyMapper {
  @override
  String call(String name) => steps.fold(name, (renamed, step) => step(renamed));
}

String _camel(String name) => switch (_words(name)) {
  [] => '',
  [ final first, ...final rest ] => [ first, ...rest.map(_capitalized) ].join(),
};

String _pascal(String name) => _words(name).map(_capitalized).join();

String _snake(String name) => _words(name).join('_');

String _kebab(String name) => _words(name).join('-');

String _upper(String name) => name.toUpperCase();

String _lower(String name) => name.toLowerCase();

final _word = RegExp(r'[A-Z]?[a-z0-9]+|[A-Z]+(?![a-z])|[A-Z]+(?=[A-Z][a-z])|[0-9]+');

/// [name]'s words, in lowercase.
List<String> _words(String name) => [ for (final match in _word.allMatches(name)) match[0]!.toLowerCase() ];

String _capitalized(String word) => switch (word) {
  '' => '',
  _ => '${word[0].toUpperCase()}${word.substring(1)}',
};
