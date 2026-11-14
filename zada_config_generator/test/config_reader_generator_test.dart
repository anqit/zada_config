import 'package:build/build.dart';
import 'package:build_test/build_test.dart';
import 'package:test/test.dart';
import 'package:zada_config_generator/builder.dart';

Future<TestBuilderResult> _build(String schema, [ Map<String, String> others = const {} ]) async {
  final readerWriter = TestReaderWriter(rootPackage: 'a');
  await readerWriter.testing.loadIsolateSources();
  final (imports, body) = _splitImports(schema);

  return testBuilder(
    configReaderBuilder(BuilderOptions.empty),
    {
      'a|lib/schema.dart': [
        "import 'package:zada_config/zada_config.dart';",
        ...imports,
        "part 'schema.g.dart';",
        body,
      ].join('\n'),
      for (final MapEntry(:key, :value) in others.entries) 'a|lib/$key': value,
    },
    generateFor: { 'a|lib/schema.dart' },
    rootPackage: 'a',
    readerWriter: readerWriter,
  );
}

(List<String>, String) _splitImports(String source) {
  final lines = source.split('\n');
  final imports = lines.takeWhile((l) => l.startsWith('import ')).toList();
  return (imports, lines.skip(imports.length).join('\n'));
}

Future<String> _generated(String schema, [ Map<String, String> others = const {} ]) async {
  final result = await _build(schema, others);
  expect(result.errors, isEmpty);
  final output = result.readerWriter.testing.readString(AssetId('a', '.dart_tool/build/generated/a/lib/schema.config_reader.g.part'));
  return output.replaceAll(_whitespace, '');
}

final _whitespace = RegExp(r'\s');

Matcher _code(String code) => contains(code.replaceAll(_whitespace, ''));

Future<String> _error(String schema, [ Map<String, String> others = const {} ]) async {
  final result = await _build(schema, others);
  expect(result.succeeded, isFalse);
  return result.errors.join('\n');
}

void main() {
  group('fields', () {
    test('built-in types, nullables, defaults and keys', () async {
      final output = await _generated('''
@ConfigSchema()
class Server(
  final String host,
  final int? port,
  [ final double timeout = 2.5, ]
);

@ConfigSchema()
class Flags({ @ConfigKey('is-on') required final bool on, final Uri? link });
''');

      expect(output, _code("cursor.at('host').read(ConfigReader.string)"));
      expect(output, _code("cursor.at('port').maybeRead(ConfigReader.integer)"));
      expect(output, _code("cursor.at('timeout').maybeRead(ConfigReader.number.map((n) => n.toDouble())).map((v) => v ?? 2.5)"));
      expect(output, _code('Server(\$host.getOrThrow, \$port.getOrThrow, \$timeout.getOrThrow)'));
      expect(output, _code("cursor.at('is-on').read(ConfigReader.boolean)"));
      expect(output, _code('Flags(on: \$on.getOrThrow, link: \$link.getOrThrow)'));
    });

    test('nested schemas use their generated reader', () async {
      final output = await _generated('''
@ConfigSchema()
class Inner(final int value);

@ConfigSchema()
class Outer(final Inner inner);
''');

      expect(output, _code(r"cursor.at('inner').read($InnerReader)"));
    });

    test('nested schemas resolve regardless of declaration or build order', () async {
      final output = await _generated(
        '''
import 'inner.dart';

@ConfigSchema()
class Outer(final Inner inner, final Later later);

@ConfigSchema()
class Later(final int value);
''',
        {
          'inner.dart': '''
import 'package:zada_config/zada_config.dart';

@ConfigSchema()
class Inner(final int value);
''',
        },
      );

      expect(output, _code(r"cursor.at('inner').read($InnerReader)"));
      expect(output, _code(r"cursor.at('later').read($LaterReader)"));
    });
  });

  group('generated readers', () {
    test('are public, or private for private classes', () async {
      final output = await _generated('''
@ConfigSchema()
class Public(final int value);

@ConfigSchema()
class _Private(final int value);
''');

      expect(output, _code(r'final ConfigReader<Public> $PublicReader = '));
      expect(output, _code(r'final ConfigReader<_Private> _$_PrivateReader = '));
    });

    test('are the default for nested schemas without a reader hook', () async {
      final output = await _generated(
        '''
import 'inner.dart' as i;

@ConfigSchema()
class _Local(final int value);

@ConfigSchema()
class Outer(final i.Inner inner, final _Local local);
''',
        {
          'inner.dart': '''
import 'package:zada_config/zada_config.dart';

@ConfigSchema()
class Inner(final int value);
''',
        },
      );

      expect(output, _code(r"cursor.at('inner').read(i.$InnerReader)"));
      expect(output, _code(r"cursor.at('local').read(_$_LocalReader)"));
    });

    test('follow exports', () async {
      final output = await _generated(
        '''
import 'barrel.dart';

@ConfigSchema()
class Outer(final Inner inner);
''',
        {
          'barrel.dart': "export 'inner.dart';\n",
          'inner.dart': '''
import 'package:zada_config/zada_config.dart';

@ConfigSchema()
class Inner(final int value);
''',
        },
      );

      expect(output, _code(r"cursor.at('inner').read($InnerReader)"));
    });

    test('hidden by combinators are reported', () async {
      final error = await _error(
        '''
import 'inner.dart' show Inner;
import 'barrel.dart';

@ConfigSchema()
class Outer(final Inner inner, final Other other);
''',
        {
          'barrel.dart': r"export 'other.dart' hide $OtherReader;" '\n',
          'inner.dart': '''
import 'package:zada_config/zada_config.dart';

@ConfigSchema()
class Inner(final int value);
''',
          'other.dart': '''
import 'package:zada_config/zada_config.dart';

@ConfigSchema()
class Other(final int value);
''',
        },
      );

      expect(error, contains(
        r'inner (Inner): not in scope; found $InnerReader (generated for Inner.new) in package:a/inner.dart, import it here',
      ));
      expect(error, contains(r'other (Other): not in scope; found $OtherReader (generated for Other.new) in package:a/other.dart'));
    });
  });

  group('named schemas', () {
    test('a class can have a default and named constructor schemas', () async {
      final output = await _generated('''
@ConfigSchema()
class Endpoint(final String host, final int port) {
  @ConfigSchema(name: 'url')
  Endpoint.parse(String url) : this(Uri.parse(url).host, Uri.parse(url).port);
}

@ConfigSchema()
class Uses(final Endpoint api, @ConfigKey.reader('url') final Endpoint? auth);
''');

      expect(output, _code(r'final ConfigReader<Endpoint> $EndpointReader = '));
      expect(output, _code(r'final ConfigReader<Endpoint> $EndpointReader$url = '));
      expect(output, _code(r"cursor.at('url').read(ConfigReader.string)"));
      expect(output, _code(r"cursor.at('api').read($EndpointReader)"));
      expect(output, _code(r"cursor.at('auth').maybeRead($EndpointReader$url)"));
    });

    test('a named class schema has no default', () async {
      final error = await _error('''
@ConfigSchema(name: 'inner')
class Inner(final int value);

@ConfigSchema()
class Uses(final Inner inner);
''');

      expect(error, contains('inner (Inner): no default reader; named readers in scope: inner'));
    });

    test('named schemas from other libraries keep the prefix', () async {
      final output = await _generated(
        '''
import 'inner.dart' as i;

@ConfigSchema()
class Uses(@ConfigKey.reader('compact') final i.Inner inner);
''',
        {
          'inner.dart': '''
import 'package:zada_config/zada_config.dart';

class Inner(final int value) {
  @ConfigSchema(name: 'compact')
  Inner.compact(String value) : this(int.parse(value));
}
''',
        },
      );

      expect(output, _code(r"cursor.at('inner').read(i.$InnerReader$compact)"));
    });

    test('a class and its chosen constructor can both be annotated when distinguishable', () async {
      final output = await _generated('''
@ConfigSchema()
class Inner {
  @ConfigSchema(name: 'other')
  Inner(int value);
}
''');

      expect(output, _code(r'final ConfigReader<Inner> $InnerReader = '));
      expect(output, _code(r'final ConfigReader<Inner> $InnerReader$other = '));

      final unnamed = await _error('''
@ConfigSchema()
class Inner {
  @ConfigSchema()
  Inner(int value);
}
''');

      expect(unnamed, contains('only one unnamed @ConfigSchema is allowed for Inner; name the others'));

      final clash = await _error('''
@ConfigSchema(name: 'same')
class Inner {
  @ConfigSchema(name: 'same')
  Inner(int value);
}
''');

      expect(clash, contains("reader name 'same' is used by multiple readers"));
    });

    test('named constructor schemas cannot share a name', () async {
      final error = await _error('''
class Inner {
  @ConfigSchema(name: 'same')
  Inner.a(int value);

  @ConfigSchema(name: 'same')
  Inner.b(int value);
}
''');

      expect(error, contains("reader name 'same' is used by multiple readers"));
    });

    test('schema names clash with reader names', () async {
      final error = await _error('''
@ConfigSchema(name: 'count')
class Count(final int value);

@ConfigSchema(name: 'count')
final ConfigReader<int> countReader = ConfigReader.integer;
''');

      expect(error, contains("reader name 'count' is used by multiple readers"));
    });
  });

  group('constructors', () {
    test('an annotated constructor is used over the default', () async {
      final output = await _generated('''
class Choice {
  final int value;

  Choice(this.value);

  @ConfigSchema()
  Choice.fromText(String text) : value = int.parse(text);
}
''');

      expect(output, _code('Choice.fromText(\$text.getOrThrow)'));
    });

    test('only one unnamed schema per class', () async {
      final error = await _error('''
class Choice {
  @ConfigSchema()
  Choice.a();

  @ConfigSchema()
  Choice.b();
}
''');

      expect(error, contains('only one unnamed @ConfigSchema is allowed for Choice; name the others'));
    });
  });

  group('reader schemas', () {
    test('every supported shape', () async {
      final output = await _generated('''
class A(final int v);
class B(final int v);
class C(final int v);
class D(final int v);

@ConfigSchema()
final ConfigReader<A> aReader = ConfigReader.integer.map(A.new);

@ConfigSchema()
ConfigReader<B> get bReader => ConfigReader.integer.map(B.new);

@ConfigSchema()
ConfigReader<C> cReader() => ConfigReader.integer.map(C.new);

class Readers {
  @ConfigSchema()
  static ConfigResult<D> readD(ConfigCursor cursor) => cursor.asInteger().map(D.new);
}

@ConfigSchema()
class Uses(final A a, final B b, final C c, final D d);
''');

      expect(output, _code("cursor.at('a').read(aReader)"));
      expect(output, _code("cursor.at('b').read(bReader)"));
      expect(output, _code("cursor.at('c').read(cReader())"));
      expect(output, _code("cursor.at('d').read(ConfigReader(Readers.readD))"));
    });

    test('readers from prefixed imports keep the prefix', () async {
      final output = await _generated(
        '''
import 'readers.dart' as r;

@ConfigSchema()
class Uses(final r.Seconds timeout);
''',
        {
          'readers.dart': '''
import 'package:zada_config/zada_config.dart';

class Seconds(final int value);

@ConfigSchema()
final ConfigReader<Seconds> secondsReader = ConfigReader.integer.map(Seconds.new);
''',
        },
      );

      expect(output, _code("cursor.at('timeout').read(r.secondsReader)"));
    });

    test('named readers are selected by @ConfigKey', () async {
      final output = await _generated('''
class Seconds(final int value);
class Base();
class Derived() extends Base;

@ConfigSchema(name: 'seconds')
final ConfigReader<Seconds> secondsReader = ConfigReader.integer.map(Seconds.new);

@ConfigSchema(name: 'derived')
ConfigResult<Derived> readDerived(ConfigCursor cursor) => cursor.asInteger().map((_) => Derived());

@ConfigSchema()
class Uses(
  @ConfigKey('timeout', reader: 'seconds') final Seconds timeout,
  @ConfigKey.reader('seconds') final Seconds? delay,
  @ConfigKey.reader('derived') final Base base,
);
''');

      expect(output, _code("cursor.at('timeout').read(secondsReader)"));
      expect(output, _code("cursor.at('delay').maybeRead(secondsReader)"));
      expect(output, _code("cursor.at('base').read(ConfigReader(readDerived))"));
    });

    test('named readers are never used implicitly', () async {
      final error = await _error('''
class Seconds(final int value);

@ConfigSchema(name: 'seconds')
final ConfigReader<Seconds> secondsReader = ConfigReader.integer.map(Seconds.new);

@ConfigSchema(name: 'millis')
final ConfigReader<Seconds> millisReader = ConfigReader.integer.map((ms) => Seconds(ms ~/ 1000));

@ConfigSchema()
class Uses(final Seconds timeout);
''');

      expect(error, contains(
        'timeout (Seconds): no default reader; named readers in scope: seconds, millis - pick one with @ConfigKey(reader: ...)',
      ));
    });

    test('a named reader alongside a default', () async {
      final output = await _generated('''
class Seconds(final int value);

@ConfigSchema()
final ConfigReader<Seconds> secondsReader = ConfigReader.integer.map(Seconds.new);

@ConfigSchema(name: 'millis')
final ConfigReader<Seconds> millisReader = ConfigReader.integer.map((ms) => Seconds(ms ~/ 1000));

@ConfigSchema()
class Uses(final Seconds timeout, @ConfigKey.reader('millis') final Seconds delay);
''');

      expect(output, _code("cursor.at('timeout').read(secondsReader)"));
      expect(output, _code("cursor.at('delay').read(millisReader)"));
    });

    test('unknown and mistyped names are reported', () async {
      final error = await _error(
        '''
@ConfigSchema(name: 'count')
final ConfigReader<int> countReader = ConfigReader.integer;

@ConfigSchema()
class Uses(
  @ConfigKey.reader('count') final String label,
  @ConfigKey.reader('elsewhere') final int value,
  @ConfigKey.reader('nowhere') final int other,
);
''',
        {
          'readers.dart': '''
import 'package:zada_config/zada_config.dart';

@ConfigSchema(name: 'elsewhere')
final ConfigReader<int> elsewhereReader = ConfigReader.integer;
''',
        },
      );

      expect(error, contains("label (String): reader 'count' (countReader in package:a/schema.dart) reads int, not String"));
      expect(error, contains(
        "value (int): reader 'elsewhere' is not in scope; found elsewhereReader in package:a/readers.dart, import it here",
      ));
      expect(error, contains("other (int): no @ConfigSchema(name: 'nowhere') found"));
    });

    test('names must be unique', () async {
      final error = await _error('''
@ConfigSchema(name: 'count')
final ConfigReader<int> one = ConfigReader.integer;

@ConfigSchema(name: 'count')
final ConfigReader<String> two = ConfigReader.string;
''');

      expect(error, contains("reader name 'count' is used by multiple readers: one in package:a/schema.dart, two in package:a/schema.dart"));
    });

    test('names must be unique across imports', () async {
      final error = await _error(
        '''
import 'readers.dart';

@ConfigSchema(name: 'count')
final ConfigReader<int> one = ConfigReader.integer;

@ConfigSchema()
class Uses(final int value);
''',
        {
          'readers.dart': '''
import 'package:zada_config/zada_config.dart';

@ConfigSchema(name: 'count')
final ConfigReader<int> two = ConfigReader.integer;
''',
        },
      );

      expect(error, contains("reader name 'count' is used by multiple readers"));
    });

    test('nullable defaults only serve fields that accept null', () async {
      final output = await _generated('''
class Seconds(final int value);

@ConfigSchema()
final ConfigReader<Seconds?> optionalSeconds = ConfigReader.integer.map((s) => s == 0 ? null : Seconds(s));

@ConfigSchema()
class Uses(final Seconds? timeout, [ final Seconds delay = const Seconds(1), ]);
''');

      expect(output, _code("cursor.at('timeout').maybeRead(optionalSeconds)"));
      expect(output, _code("cursor.at('delay').maybeRead(optionalSeconds).map((v) => v ?? const Seconds(1))"));

      final error = await _error('''
class Seconds(final int value);

@ConfigSchema()
final ConfigReader<Seconds?> optionalSeconds = ConfigReader.integer.map((s) => s == 0 ? null : Seconds(s));

@ConfigSchema()
class Uses(final Seconds timeout);
''');

      expect(error, contains('timeout (Seconds): annotate the type or a ConfigReader<Seconds> with @ConfigSchema'));
    });

    test('nullable fields prefer a nullable default and fall back to a non-null one', () async {
      final output = await _generated('''
class Seconds(final int value);
class Millis(final int value);

@ConfigSchema()
final ConfigReader<Seconds> seconds = ConfigReader.integer.map(Seconds.new);

@ConfigSchema()
final ConfigReader<Seconds?> optionalSeconds = ConfigReader.integer.map((s) => s == 0 ? null : Seconds(s));

@ConfigSchema()
final ConfigReader<Millis> millis = ConfigReader.integer.map(Millis.new);

@ConfigSchema()
class Uses(final Seconds required, final Seconds? optional, final Millis? fallback);
''');

      expect(output, _code("cursor.at('required').read(seconds)"));
      expect(output, _code("cursor.at('optional').maybeRead(optionalSeconds)"));
      expect(output, _code("cursor.at('fallback').maybeRead(millis)"));
    });

    test('named nullable readers need a field that accepts null', () async {
      final output = await _generated('''
@ConfigSchema(name: 'port')
final ConfigReader<int?> portReader = ConfigReader.integer.map((p) => p == 0 ? null : p);

@ConfigSchema()
class Uses(@ConfigKey.reader('port') final int? port, [ @ConfigKey.reader('port') final int fallback = 80, ]);
''');

      expect(output, _code("cursor.at('port').maybeRead(portReader)"));
      expect(output, _code("cursor.at('fallback').maybeRead(portReader).map((v) => v ?? 80)"));

      final error = await _error('''
@ConfigSchema(name: 'port')
final ConfigReader<int?> portReader = ConfigReader.integer.map((p) => p == 0 ? null : p);

@ConfigSchema()
class Uses(@ConfigKey.reader('port') final int port);
''');

      expect(error, contains("port (int): reader 'port' (portReader in package:a/schema.dart) reads int?, not int"));
    });

    test('an unsupported shape fails even when unused', () async {
      final error = await _error('''
@ConfigSchema()
int notAReader = 3;
''');

      expect(error, contains('@ConfigSchema must annotate a class, a constructor, a ConfigReader<T>'));
    });

    test('instance members are rejected', () async {
      final error = await _error('''
class Holder {
  @ConfigSchema()
  final ConfigReader<int> reader = ConfigReader.integer;
}
''');

      expect(error, contains('@ConfigSchema readers must be top-level or static'));
    });
  });

  group('annotation misuse', () {
    test('@ConfigSchema outside a class', () async {
      final error = await _error('''
@ConfigSchema()
enum Mode { a, b }
''');

      expect(error, contains('@ConfigSchema must annotate a class, a constructor, or a reader'));
    });

    test('@ConfigSchema on an abstract class without a factory', () async {
      final error = await _error('''
@ConfigSchema()
abstract class Base(final int value);
''');

      expect(error, contains('@ConfigSchema on abstract class Base needs a factory constructor'));
    });

    test('invalid reader names', () async {
      final error = await _error('''
@ConfigSchema(name: 'not-valid')
class Inner(final int value);
''');

      expect(error, contains("reader name 'not-valid' must be a valid Dart identifier"));
    });

    test('@ConfigKey outside a schema constructor', () async {
      final error = await _error('''
class Plain(@ConfigKey('v') final int value);
''');

      expect(error, contains('@ConfigKey must annotate a parameter of a @ConfigSchema constructor'));
    });

    test('@ConfigKey on a non-schema constructor of a schema class', () async {
      final error = await _error('''
class Choice {
  @ConfigSchema()
  Choice(int value);

  Choice.other(@ConfigKey('v') int value);
}
''');

      expect(error, contains('@ConfigKey must annotate a parameter of a @ConfigSchema constructor'));
    });
  });

  group('resolution errors', () {
    test('built-in readers compete with other defaults', () async {
      final error = await _error('''
@ConfigSchema()
final ConfigReader<int> lenientInt = ConfigReader.integer;

@ConfigSchema()
class Uses(final int value);
''');

      expect(error, contains('value (int): multiple readers in scope: ConfigReader.integer, lenientInt'));
    });

    test('a class schema and a given reader for the same type are ambiguous', () async {
      final error = await _error('''
@ConfigSchema()
class Inner(final int value);

@ConfigSchema()
final ConfigReader<Inner> innerReader = ConfigReader.integer.map(Inner.new);

@ConfigSchema()
class Outer(final Inner inner);
''');

      expect(error, contains(r'inner (Inner): multiple readers in scope: $InnerReader, innerReader'));
    });

    test('problems are reported by the library that has them', () async {
      final result = await _build(
        '''
import 'readers.dart';

@ConfigSchema()
class Uses(final int value);
''',
        {
          'readers.dart': '''
import 'package:zada_config/zada_config.dart';

@ConfigSchema()
int notAReader = 3;
''',
        },
      );

      expect(result.errors.single, contains('package:a/readers.dart'));
      expect(
        result.readerWriter.testing.exists(AssetId('a', '.dart_tool/build/generated/a/lib/schema.config_reader.g.part')),
        isTrue,
      );
    });

    test('problems in a library are reported together', () async {
      final error = await _error('''
@ConfigSchema()
int notAReader = 3;

@ConfigSchema()
enum Mode { a }
''');

      expect(error, contains('2 @ConfigSchema problems'));
      expect(error, contains('@ConfigSchema must annotate a class, a constructor, a ConfigReader<T>'));
      expect(error, contains('@ConfigSchema must annotate a class, a constructor, or a reader'));
    });

    test('a reader declared elsewhere is suggested', () async {
      final error = await _error(
        '''
import 'seconds.dart';

@ConfigSchema()
class Uses(final Seconds timeout, final Object other);
''',
        {
          'seconds.dart': 'class Seconds(final int value);\n',
          'readers.dart': '''
import 'package:zada_config/zada_config.dart';
import 'seconds.dart';

@ConfigSchema()
final ConfigReader<Seconds> secondsReader = ConfigReader.integer.map(Seconds.new);
''',
        },
      );

      expect(error, contains('Uses: 2 parameters have no reader'));
      expect(error, contains('timeout (Seconds): not in scope; found secondsReader in package:a/readers.dart, import it here'));
      expect(error, contains('other (Object): annotate the type or a ConfigReader<Object> with @ConfigSchema'));
    });

    test('two readers in scope are ambiguous', () async {
      final error = await _error('''
class Seconds(final int value);

@ConfigSchema()
final ConfigReader<Seconds> one = ConfigReader.integer.map(Seconds.new);

@ConfigSchema()
final ConfigReader<Seconds> two = ConfigReader.integer.map(Seconds.new);

@ConfigSchema()
class Uses(final Seconds timeout);
''');

      expect(error, contains('timeout (Seconds): multiple readers in scope: one, two'));
    });
  });
}
