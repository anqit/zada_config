/// A rule for `@ConfigReadable(rename:)` that rewrites a Dart name: one of the built-in cases, any top-level or static
/// function with [KeyMapper.of], or several rules in turn with [KeyMapper.chain]. A mapper can be called like a
/// function.
///
/// The built-in cases split a name into words at each `_`, `-` or space, before a capital that comes after a lowercase
/// letter or digit, and before the last capital of a run when a lowercase letter comes next. Digits stay with the word
/// before them: `serverClientId` is server, client, id; `httpURL` is http, url; `URLParser` is url, parser;
/// `HTTP2Server` and `http2Server` are both http2, server.
sealed class const KeyMapper() {
  /// `serverClientId`
  static const KeyMapper camel = _BuiltIn('camel', _camel);

  /// `ServerClientId`
  static const KeyMapper pascal = _BuiltIn('pascal', _pascal);

  /// `server_client_id`
  static const KeyMapper snake = _BuiltIn('snake', _snake);

  /// `server-client-id`
  static const KeyMapper kebab = _BuiltIn('kebab', _kebab);

  /// `SERVER_CLIENT_ID`
  static const KeyMapper screamingSnake = KeyMapper.chain([ snake, upper ]);

  /// The whole name in uppercase, without splitting it.
  static const KeyMapper upper = _BuiltIn('upper', _upper);

  /// The whole name in lowercase, without splitting it.
  static const KeyMapper lower = _BuiltIn('lower', _lower);

  /// The built-in mappers that aren't chains, by the name of their constant; the generator uses it to apply them while
  /// generating.
  static const Map<String, KeyMapper> builtIns = {
    'camel': camel,
    'pascal': pascal,
    'snake': snake,
    'kebab': kebab,
    'upper': upper,
    'lower': lower,
  };

  /// A mapper that applies [rule].
  const factory KeyMapper.of(String Function(String) rule) = _Rule;

  /// Each of [steps] in turn, each rewriting the result of the step before it.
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

/// A built-in mapper, held by [KeyMapper]'s constant named [constant].
final class const _BuiltIn(final String constant, final String Function(String) rule) extends KeyMapper {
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

/// A word: an optional capital and then lowercase letters or digits, or a run of capitals and then any digits, which
/// leaves the last capital to the word after it when that word continues in lowercase.
final _word = RegExp(r'[A-Z]?[a-z0-9]+|[A-Z]+[0-9]*(?![a-z])');

/// [name]'s words, in lowercase.
List<String> _words(String name) => [ for (final match in _word.allMatches(name)) match[0]!.toLowerCase() ];

String _capitalized(String word) => switch (word) {
  '' => '',
  _ => '${word[0].toUpperCase()}${word.substring(1)}',
};
