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
class Inner(final int value) {
  static final ConfigReader<Inner> reader = _\$InnerReader;
}

@ConfigSchema()
class Outer(final Inner inner);
''');

      expect(output, _code("cursor.at('inner').read(Inner.reader)"));
    });

    test('nested schemas resolve regardless of declaration or build order', () async {
      final output = await _generated(
        '''
import 'inner.dart';

@ConfigSchema()
class Outer(final Inner inner, final Later later);

@ConfigSchema()
class Later(final int value) {
  static final ConfigReader<Later> reader = _\$LaterReader;
}
''',
        {
          'inner.dart': '''
import 'package:zada_config/zada_config.dart';

@ConfigSchema()
class Inner(final int value) {
  static final reader = _\$InnerReader;
}
''',
        },
      );

      expect(output, _code("cursor.at('inner').read(Inner.reader)"));
      expect(output, _code("cursor.at('later').read(Later.reader)"));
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

    test('a reader hook is preferred', () async {
      final output = await _generated('''
@ConfigSchema()
class Inner(final int value) {
  static final ConfigReader<Inner> reader = \$InnerReader;
}

@ConfigSchema()
class Outer(final Inner inner);
''');

      expect(output, _code("cursor.at('inner').read(Inner.reader)"));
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
        r'inner (Inner): Inner is a @ConfigSchema but its generated reader $InnerReader is not visible here;'
            ' import it, or give Inner a static `ConfigReader<Inner> reader`',
      ));
      expect(error, contains(r'other (Other): Other is a @ConfigSchema but its generated reader $OtherReader is not visible here'));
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

    test('only one constructor can be annotated', () async {
      final error = await _error('''
class Choice {
  @ConfigSchema()
  Choice.a();

  @ConfigSchema()
  Choice.b();
}
''');

      expect(error, contains('only one constructor of Choice can be annotated with @ConfigSchema'));
    });
  });

  group('custom readers', () {
    test('every supported shape', () async {
      final output = await _generated('''
class A(final int v);
class B(final int v);
class C(final int v);
class D(final int v);

@CustomReader()
final ConfigReader<A> aReader = ConfigReader.integer.map(A.new);

@CustomReader()
ConfigReader<B> get bReader => ConfigReader.integer.map(B.new);

@CustomReader()
ConfigReader<C> cReader() => ConfigReader.integer.map(C.new);

class Readers {
  @CustomReader()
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

@CustomReader()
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

@CustomReader(name: 'seconds')
final ConfigReader<Seconds> secondsReader = ConfigReader.integer.map(Seconds.new);

@CustomReader(name: 'derived')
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

@CustomReader(name: 'seconds')
final ConfigReader<Seconds> secondsReader = ConfigReader.integer.map(Seconds.new);

@CustomReader(name: 'millis')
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

@CustomReader()
final ConfigReader<Seconds> secondsReader = ConfigReader.integer.map(Seconds.new);

@CustomReader(name: 'millis')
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
@CustomReader(name: 'count')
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

@CustomReader(name: 'elsewhere')
final ConfigReader<int> elsewhereReader = ConfigReader.integer;
''',
        },
      );

      expect(error, contains("label (String): reader 'count' (countReader in package:a/schema.dart) reads int, not String"));
      expect(error, contains(
        "value (int): reader 'elsewhere' is not in scope; found elsewhereReader in package:a/readers.dart, import it here",
      ));
      expect(error, contains("other (int): no @CustomReader(name: 'nowhere') found"));
    });

    test('names must be unique', () async {
      final error = await _error('''
@CustomReader(name: 'count')
final ConfigReader<int> one = ConfigReader.integer;

@CustomReader(name: 'count')
final ConfigReader<String> two = ConfigReader.string;
''');

      expect(error, contains("reader name 'count' is used by multiple readers: one in package:a/schema.dart, two in package:a/schema.dart"));
    });

    test('names must be unique across imports', () async {
      final error = await _error(
        '''
import 'readers.dart';

@CustomReader(name: 'count')
final ConfigReader<int> one = ConfigReader.integer;

@ConfigSchema()
class Uses(final int value);
''',
        {
          'readers.dart': '''
import 'package:zada_config/zada_config.dart';

@CustomReader(name: 'count')
final ConfigReader<int> two = ConfigReader.integer;
''',
        },
      );

      expect(error, contains("reader name 'count' is used by multiple readers"));
    });

    test('nullable defaults only serve fields that accept null', () async {
      final output = await _generated('''
class Seconds(final int value);

@CustomReader()
final ConfigReader<Seconds?> optionalSeconds = ConfigReader.integer.map((s) => s == 0 ? null : Seconds(s));

@ConfigSchema()
class Uses(final Seconds? timeout, [ final Seconds delay = const Seconds(1), ]);
''');

      expect(output, _code("cursor.at('timeout').maybeRead(optionalSeconds)"));
      expect(output, _code("cursor.at('delay').maybeRead(optionalSeconds).map((v) => v ?? const Seconds(1))"));

      final error = await _error('''
class Seconds(final int value);

@CustomReader()
final ConfigReader<Seconds?> optionalSeconds = ConfigReader.integer.map((s) => s == 0 ? null : Seconds(s));

@ConfigSchema()
class Uses(final Seconds timeout);
''');

      expect(error, contains('timeout (Seconds): annotate the type with @ConfigSchema'));
    });

    test('nullable fields prefer a nullable default and fall back to a non-null one', () async {
      final output = await _generated('''
class Seconds(final int value);
class Millis(final int value);

@CustomReader()
final ConfigReader<Seconds> seconds = ConfigReader.integer.map(Seconds.new);

@CustomReader()
final ConfigReader<Seconds?> optionalSeconds = ConfigReader.integer.map((s) => s == 0 ? null : Seconds(s));

@CustomReader()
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
@CustomReader(name: 'port')
final ConfigReader<int?> portReader = ConfigReader.integer.map((p) => p == 0 ? null : p);

@ConfigSchema()
class Uses(@ConfigKey.reader('port') final int? port, [ @ConfigKey.reader('port') final int fallback = 80, ]);
''');

      expect(output, _code("cursor.at('port').maybeRead(portReader)"));
      expect(output, _code("cursor.at('fallback').maybeRead(portReader).map((v) => v ?? 80)"));

      final error = await _error('''
@CustomReader(name: 'port')
final ConfigReader<int?> portReader = ConfigReader.integer.map((p) => p == 0 ? null : p);

@ConfigSchema()
class Uses(@ConfigKey.reader('port') final int port);
''');

      expect(error, contains("port (int): reader 'port' (portReader in package:a/schema.dart) reads int?, not int"));
    });

    test('an unsupported shape fails even when unused', () async {
      final error = await _error('''
@CustomReader()
int notAReader = 3;
''');

      expect(error, contains('@CustomReader must annotate a ConfigReader<T>'));
    });

    test('instance members are rejected', () async {
      final error = await _error('''
class Holder {
  @CustomReader()
  final ConfigReader<int> reader = ConfigReader.integer;
}
''');

      expect(error, contains('@CustomReader must annotate a top-level or static declaration'));
    });
  });

  group('annotation misuse', () {
    test('@ConfigSchema outside a class', () async {
      final error = await _error('''
@ConfigSchema()
enum Mode { a, b }
''');

      expect(error, contains('@ConfigSchema must annotate a class or one of its constructors'));
    });

    test('@ConfigSchema on an abstract class without a factory', () async {
      final error = await _error('''
@ConfigSchema()
abstract class Base(final int value);
''');

      expect(error, contains('@ConfigSchema on abstract class Base needs a factory constructor'));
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

@CustomReader()
final ConfigReader<Seconds> secondsReader = ConfigReader.integer.map(Seconds.new);
''',
        },
      );

      expect(error, contains('Uses: 2 parameters have no reader'));
      expect(error, contains('timeout (Seconds): not in scope; found @CustomReader secondsReader in package:a/readers.dart'));
      expect(error, contains('other (Object): annotate the type with @ConfigSchema or declare a @CustomReader ConfigReader<Object>'));
    });

    test('two readers in scope are ambiguous', () async {
      final error = await _error('''
class Seconds(final int value);

@CustomReader()
final ConfigReader<Seconds> one = ConfigReader.integer.map(Seconds.new);

@CustomReader()
final ConfigReader<Seconds> two = ConfigReader.integer.map(Seconds.new);

@ConfigSchema()
class Uses(final Seconds timeout);
''');

      expect(error, contains('timeout (Seconds): multiple readers in scope: one, two'));
    });
  });
}
