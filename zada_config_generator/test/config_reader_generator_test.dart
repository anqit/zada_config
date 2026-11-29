import 'dart:io';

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

Future<TestBuilderResult> _buildFixture(String fixture) async {
  final readerWriter = TestReaderWriter(rootPackage: 'a');
  await readerWriter.testing.loadIsolateSources();

  return testBuilder(
    configReaderBuilder(BuilderOptions.empty),
    {
      for (final file in Directory('test/errors/$fixture').listSync().whereType<File>())
        if (file.path.endsWith('.dart')) 'a|lib/${file.uri.pathSegments.last}': file.readAsStringSync(),
    },
    rootPackage: 'a',
    readerWriter: readerWriter,
  );
}

Future<String> _errorOf(String fixture) async {
  final result = await _buildFixture(fixture);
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
      expect(output, _code("cursor.at('port').read(ConfigReader.integer.nullable)"));
      expect(output, _code("cursor.at('timeout').read(ConfigReader.doubleReader.withDefault(2.5))"));
      expect(output, _code('Server(\$host, \$port, \$timeout,)'));
      expect(output, _code("cursor.at('is-on').read(ConfigReader.boolean)"));
      expect(output, _code("cursor.at('link').read(ConfigReader.uri.optional)"));
      expect(output, _code('Flags(on: \$on, link: \$link)'));
    });

    test('raw maps and lists use the built-in raw readers', () async {
      final output = await _generated('''
@ConfigSchema()
class Raw(final Map<String, dynamic> map, final List<dynamic> list, final Map<String, Object?> objects);
''');

      expect(output, _code(r"cursor.at('map').read(ConfigReader.rawMap)"));
      expect(output, _code(r"cursor.at('list').read(ConfigReader.rawList)"));
      expect(output, _code(r"cursor.at('objects').read(ConfigReader.rawMap)"));
    });

    test('schema readers reject an explicit null', () async {
      final output = await _generated('''
@ConfigSchema()
class Server([ final int port = 80, ]);
''');

      expect(output, _code(r'final ConfigReader<Server> $ServerReader = ConfigReader((cursor) {'));
      expect(output, _code('Server(\$port)); }).notNull;'));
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
      final error = await _errorOf('hidden_by_combinators_are_reported');

      expect(error, contains(
        r'inner (Inner): not in scope; found Inner in package:a/inner.dart, import it here',
      ));
      expect(error, contains(r'other (Other): not in scope; found Other in package:a/other.dart'));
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
      expect(output, _code(r"cursor.at('auth').read($EndpointReader$url.nullable)"));
    });

    test('a named class schema has no default', () async {
      final error = await _errorOf('a_named_class_schema_has_no_default');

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

      final unnamed = await _errorOf('class_and_constructor_both_unnamed');

      expect(unnamed, contains('multiple unnamed readers for Inner: Inner in package:a/schema.dart, Inner in package:a/schema.dart'));

      final clash = await _errorOf('class_and_constructor_same_name');

      expect(clash, contains("reader name 'same' is used by multiple readers"));
    });

    test('named constructor schemas cannot share a name', () async {
      final error = await _errorOf('named_constructor_schemas_cannot_share_a_name');

      expect(error, contains("reader name 'same' is used by multiple readers"));
    });

    test('schema names clash with reader names', () async {
      final error = await _errorOf('schema_names_clash_with_reader_names');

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

      expect(output, _code('Choice.fromText(\$text)'));
    });

    test('only one unnamed schema per class', () async {
      final error = await _errorOf('only_one_unnamed_schema_per_class');

      expect(error, contains(
        'multiple unnamed readers for Choice: Choice.a in package:a/schema.dart, Choice.b in package:a/schema.dart; '
        'either remove redundant @ConfigSchema annotations or give them names to uniquely identify them',
      ));
    });

    test('several constructors need an annotation, even if only one is generative', () async {
      final error = await _errorOf('several_constructors_need_an_annotation');

      expect(error, contains('@ConfigSchema class Token needs a primary, unnamed, or only constructor'));
    });

    test('an abstract class uses its factory over a generative constructor', () async {
      final output = await _generated('''
@ConfigSchema()
abstract class Base {
  Base(this.value);

  factory Base.parse(String raw) => _Impl(raw.trim());

  final String value;
}

class _Impl extends Base {
  _Impl(super.value);
}
''');

      expect(output, _code('Base.parse(\$raw)'));
    });

    test('an abstract class uses its unnamed redirecting factory', () async {
      final output = await _generated('''
@ConfigSchema()
abstract class Server {
  const Server._();

  const factory Server(String host) = _Server;

  String get host;
}

class _Server extends Server {
  const _Server(this.host) : super._();

  @override
  final String host;
}
''');

      expect(output, _code('Server(\$host)'));
    });

    test('a sealed class uses its factory', () async {
      final output = await _generated('''
@ConfigSchema()
sealed class Shape {
  factory Shape(int sides) => _Polygon(sides);
}

final class _Polygon implements Shape {
  _Polygon(this.sides);

  final int sides;
}
''');

      expect(output, _code('Shape(\$sides)'));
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
      expect(output, _code("cursor.at('delay').read(secondsReader.nullable)"));
      expect(output, _code("cursor.at('base').read(ConfigReader(readDerived))"));
    });

    test('named readers are never used implicitly', () async {
      final error = await _errorOf('named_readers_are_never_used_implicitly');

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
      final error = await _errorOf('unknown_and_mistyped_names_are_reported');

      expect(error, contains("label (String): reader 'count' (countReader in package:a/schema.dart) reads int, not String"));
      expect(error, contains(
        "value (int): reader 'elsewhere' is not in scope; found elsewhereReader in package:a/readers.dart, import it here",
      ));
      expect(error, contains("other (int): no @ConfigSchema(name: 'nowhere') found"));
    });

    test('names must be unique', () async {
      final error = await _errorOf('names_must_be_unique');

      expect(error, contains("reader name 'count' is used by multiple readers: one in package:a/schema.dart, two in package:a/schema.dart"));
    });

    test('names must be unique across imports', () async {
      final error = await _errorOf('names_must_be_unique_across_imports');

      expect(error, contains("reader name 'count' is used by multiple readers"));
    });

    test('nullable defaults only serve fields that accept null', () async {
      final output = await _generated('''
class Seconds(final int value);

@ConfigSchema()
final ConfigReader<Seconds?> optionalSeconds = ConfigReader.integer.map((s) => s == 0 ? null : Seconds(s));

@ConfigSchema()
class Uses(final Seconds? timeout);
''');

      expect(output, _code("cursor.at('timeout').read(optionalSeconds.nullable)"));

      final error = await _errorOf('nullable_defaults_only_serve_fields_that_accept_null');

      expect(error, contains('timeout (Seconds): annotate the type or a ConfigReader<Seconds> with @ConfigSchema'));
      expect(error, contains('delay (Seconds): annotate the type or a ConfigReader<Seconds> with @ConfigSchema'));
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
      expect(output, _code("cursor.at('optional').read(optionalSeconds.nullable)"));
      expect(output, _code("cursor.at('fallback').read(millis.nullable)"));
    });

    test('named nullable readers need a field that accepts null', () async {
      final output = await _generated('''
@ConfigSchema(name: 'port')
final ConfigReader<int?> portReader = ConfigReader.integer.map((p) => p == 0 ? null : p);

@ConfigSchema()
class Uses(@ConfigKey.reader('port') final int? port);
''');

      expect(output, _code("cursor.at('port').read(portReader.nullable)"));

      final error = await _errorOf('named_nullable_readers_need_a_field_that_accepts_null');

      expect(error, contains("port (int): reader 'port' (portReader in package:a/schema.dart) reads int?, not int"));
      expect(error, contains("fallback (int): reader 'port' (portReader in package:a/schema.dart) reads int?, not int"));
    });

    test('an unsupported shape fails even when unused', () async {
      final error = await _errorOf('an_unsupported_shape_fails_even_when_unused');

      expect(error, contains('@ConfigSchema must annotate a class, a constructor, a ConfigReader<T>'));
    });

    test('instance members of extensions and generic classes are rejected', () async {
      final error = await _errorOf('instance_members_of_extensions_and_generic_classes_are_rejected');

      expect(error, contains("@ConfigSchema can't be used on instance members of an extension; make it static"));
      expect(error, contains("@ConfigSchema can't generate instance readers for generic Box; make it static"));
    });
  });

  group('annotation misuse', () {
    test('@ConfigSchema outside a class', () async {
      final error = await _errorOf('configschema_outside_a_class');

      expect(error, contains('@ConfigSchema must annotate a class, a constructor, a builder function, or a reader'));
    });

    test('@ConfigSchema on an abstract class without a factory', () async {
      final error = await _errorOf('configschema_on_an_abstract_class_without_a_factory');

      expect(error, contains('@ConfigSchema class Base needs a primary, unnamed, or only constructor'
          ' (factories only, since Base is abstract)'));
    });

    test('@ConfigSchema on a generative constructor of an abstract class', () async {
      final error = await _errorOf('configschema_on_a_generative_constructor_of_an_abstract_class');

      expect(error, contains('@ConfigSchema on abstract class Base needs a factory constructor'));
    });

    test('invalid reader names', () async {
      final error = await _errorOf('invalid_reader_names');

      expect(error, contains("reader name 'not-valid' must be a valid Dart identifier"));
    });

    test('@ConfigKey outside a schema constructor', () async {
      final error = await _errorOf('configkey_outside_a_schema_constructor');

      expect(error, contains('@ConfigKey must annotate a parameter of a @ConfigSchema constructor or function'));
    });

    test('@ConfigKey on a non-schema constructor of a schema class', () async {
      final error = await _errorOf('configkey_on_a_non_schema_constructor_of_a_schema_class');

      expect(error, contains('@ConfigKey must annotate a parameter of a @ConfigSchema constructor or function'));
    });

    test('@ConfigSchema applied twice', () async {
      final error = await _errorOf('configschema_applied_twice');

      expect(error, contains('@ConfigSchema can only be applied once'));
    });

    test('@ConfigKey applied twice', () async {
      final error = await _errorOf('configkey_applied_twice');

      expect(error, contains('@ConfigKey can only be applied once'));
    });
  });

  group('config keys', () {
    test('defaultValue, useDefault and required', () async {
      final output = await _generated('''
class const Seconds(final int value);

@ConfigSchema()
final ConfigReader<Seconds> seconds = ConfigReader.integer.map(Seconds.new);

@ConfigSchema(name: 'port')
final ConfigReader<int?> portReader = ConfigReader.integer.map((p) => p == 0 ? null : p);

@ConfigSchema()
class Uses(
  @ConfigKey(null, defaultValue: 80) final int port,
  @ConfigKey(null, defaultValue: Seconds(5)) final Seconds timeout,
  @ConfigKey(null, defaultValue: null) final String? name,
  [
    @ConfigKey(null, defaultValue: 2.0) final double ratio = 1.5,
    @ConfigKey(null, useDefault: .whenNull) final int retries = 3,
    @ConfigKey(null, useDefault: .whenInvalid) final int? level,
    @ConfigKey(null, required: true) final int? tag,
    @ConfigKey(null, required: true) final int count = 1,
    @ConfigKey.reader('port', useDefault: .whenNull) final int metrics = 9090,
    @ConfigKey(null, useDefault: .never) final int? link,
    @ConfigKey(null, required: true, useDefault: .never) final int limit = 5,
  ]
);
''');

      expect(output, _code("cursor.at('port').read(ConfigReader.integer.withDefault(80))"));
      expect(output, _code("cursor.at('timeout').read(seconds.withDefault(Seconds(5)))"));
      expect(output, _code("cursor.at('name').read(ConfigReader.string.optional)"));
      expect(output, _code("cursor.at('ratio').read(ConfigReader.doubleReader.withDefault(2.0))"));
      expect(output, _code(
        "cursor.at('retries').read(ConfigReader.integer.withDefault(3, fallbackWhen: ConfigFallbackBehavior.whenNull",
      ));
      expect(output, _code(
        "cursor.at('level').read(ConfigReader.integer.withNullableDefault(null, fallbackWhen: ConfigFallbackBehavior.whenInvalid",
      ));
      expect(output, _code("cursor.at('tag').read(ConfigReader.integer.nullable)"));
      expect(output, _code("cursor.at('count').read(ConfigReader.integer)"));
      expect(output, _code("cursor.at('link').read(ConfigReader.integer.nullable)"));
      expect(output, _code("cursor.at('limit').read(ConfigReader.integer)"));
      expect(output, _code(
        "cursor.at('metrics').read(portReader.withDefault(9090, fallbackWhen: ConfigFallbackBehavior.whenNull",
      ));
    });

    test('defaults are checked', () async {
      final error = await _errorOf('config_key_defaults_are_checked');

      expect(error, contains('Uses: 6 parameters have an invalid default'));
      expect(error, contains("port (int): defaultValue 'eighty' is a String"));
      expect(error, contains('ratio (double): defaultValue 2 is a int'));
      expect(error, contains("a (int): required: true can't be combined with useDefault: whenNull"));
      expect(error, contains('b (int?): defaultValue is never used when the key is required'));
      expect(error, contains('c (int): useDefault: whenNull has no default to use; add defaultValue'));
      expect(error, contains('d (int): defaultValue is never used when the key is required'));
    });
  });

  group('function builders', () {
    test('top-level functions and static methods build schemas', () async {
      final output = await _generated('''
class Server(final String host, final int port);

@ConfigSchema()
Server localServer(int port) => Server('localhost', port);

class Servers {
  @ConfigSchema(name: 'remote')
  static Server remote(String host, int port) => Server(host, port);
}

@ConfigSchema()
class Uses(final Server local, @ConfigKey.reader('remote') final Server remote);
''');

      expect(output, _code(r'final ConfigReader<Server> $ServerReader = ConfigReader((cursor) {'));
      expect(output, _code(r'localServer($port)'));
      expect(output, _code(r'final ConfigReader<Server> $ServerReader$remote = ConfigReader((cursor) {'));
      expect(output, _code(r'Servers.remote($host, $port)'));
      expect(output, _code(r"cursor.at('local').read($ServerReader)"));
      expect(output, _code(r"cursor.at('remote').read($ServerReader$remote)"));
    });

    test('a nullable builder generates a nullable reader', () async {
      final output = await _generated('''
class Server(final String host);

@ConfigSchema()
Server? maybeServer([ String? host ]) => host == null ? null : Server(host);

@ConfigSchema()
class Uses([ final Server? backup ]);
''');

      expect(output, _code(r'final ConfigReader<Server?> $ServerReader = ConfigReader((cursor) {'));
      expect(output, _code(r"cursor.at('backup').read($ServerReader.optional)"));
      expect(output, _code('}).notNullNode;'));
    });

    test('generic classes and functions are rejected', () async {
      final error = await _errorOf('generic_schemas_are_rejected');

      expect(error, contains("@ConfigSchema can't generate a reader for generic Box"));
      expect(error, contains("@ConfigSchema can't generate a reader from generic listOf"));
    });

    test('builders must be synchronous and return a class type', () async {
      final error = await _errorOf('builders_must_be_synchronous_and_return_a_class');

      expect(error, contains('@ConfigSchema builder fetchServer must be synchronous'));
      expect(error, contains('@ConfigSchema builder pair must return a class type, not (String, int)'));
    });

    test('members of an unnamed extension are rejected', () async {
      final error = await _errorOf('unnamed_extension_members_are_rejected');

      expect(error, contains("@ConfigSchema can't be used on members of an unnamed extension; name the extension"));
    });
  });

  group('collections', () {
    test('lists and maps with string keys are read with their items\' readers', () async {
      final output = await _generated('''
@ConfigSchema()
class Server(final String host);

@ConfigSchema()
class Fleet(
  final List<Server> servers,
  final Map<String, Server> byName,
  final List<int?> ports,
  final List<List<String>> groups,
  final List<String>? tags,
  [ final Map<String, double> weights = const {}, ]
);
''');

      expect(output, _code(r"cursor.at('servers').read(ConfigReader.listOf($ServerReader))"));
      expect(output, _code(r"cursor.at('byName').read(ConfigReader.mapOf($ServerReader))"));
      expect(output, _code(r"cursor.at('ports').read(ConfigReader.listOf(ConfigReader.integer.nullable))"));
      expect(output, _code(r"cursor.at('groups').read(ConfigReader.listOf(ConfigReader.listOf(ConfigReader.string)))"));
      expect(output, _code(r"cursor.at('tags').read(ConfigReader.listOf(ConfigReader.string).nullable)"));
      expect(output, _code(r"cursor.at('weights').read(ConfigReader.mapOf(ConfigReader.doubleReader).withDefault(const {})"));
    });

    test('a declared reader for a collection is used over a derived one', () async {
      final output = await _generated('''
@ConfigSchema()
final ConfigReader<List<int>> csv = ConfigReader.string.map((s) => s.split(',').map(int.parse).toList());

@ConfigSchema()
class Uses(final List<int> ports);
''');

      expect(output, _code(r"cursor.at('ports').read(csv)"));
    });

    test('collection items need a reader', () async {
      final error = await _errorOf('collection_items_need_a_reader');

      expect(error, contains(
        'list (List<Unknown>): no reader for its items (Unknown): '
        'annotate the type or a ConfigReader<Unknown> with @ConfigSchema',
      ));
      expect(error, contains(
        'nested (Map<String, List<Unknown>>): no reader for its values (List<Unknown>): '
        'no reader for its items (Unknown): annotate the type or a ConfigReader<Unknown> with @ConfigSchema',
      ));
      expect(error, contains(
        'keyed (Map<int, String>): annotate the type or a ConfigReader<Map<int, String>> with @ConfigSchema',
      ));
    });
  });

  group('instance readers', () {
    test('instance methods and readers generate getters in an extension', () async {
      final output = await _generated('''
class Location(final String path);

class Mount(final Location at, final int port, final String host, final int size, final bool flag);

class Paths(final String root) {
  @ConfigSchema()
  Location location(String path) => Location(root + path);

  @ConfigSchema(name: 'port')
  final ConfigReader<int> ports = ConfigReader.integer;

  @ConfigSchema(name: 'host')
  ConfigReader<String> get hosts => ConfigReader.string;

  @ConfigSchema(name: 'size')
  ConfigReader<int> sizes() => ConfigReader.integer;

  @ConfigSchema(name: 'flag')
  ConfigResult<bool> flag(ConfigCursor cursor) => cursor.read(ConfigReader.boolean);

  @ConfigSchema()
  Mount mount(
    Location at,
    @ConfigKey.reader('port') int port,
    @ConfigKey.reader('host') String host,
    @ConfigKey.reader('size') int size,
    @ConfigKey.reader('flag') bool flag,
  ) => Mount(at, port, host, size, flag);
}

@ConfigSchema()
class Other(final int n);
''');

      expect(output, _code(r'extension $PathsReaders on Paths {'));
      expect(output, _code(r'ConfigReader<Location> get $LocationReader => ConfigReader((cursor) {'));
      expect(output, _code(r'this.location($path)'));
      expect(output, _code(r'ConfigReader<Mount> get $MountReader => ConfigReader((cursor) {'));
      expect(output, _code(r"cursor.at('at').read(this.$LocationReader)"));
      expect(output, _code(r"cursor.at('port').read(this.ports)"));
      expect(output, _code(r"cursor.at('host').read(this.hosts)"));
      expect(output, _code(r"cursor.at('size').read(this.sizes())"));
      expect(output, _code(r"cursor.at('flag').read(ConfigReader(this.flag))"));
      expect(output, _code(r'this.mount($at, $port, $host, $size, $flag)'));
      expect(output, _code(r'final ConfigReader<Other> $OtherReader = ConfigReader((cursor) {'));
    });

    test('unnamed instance readers of different classes don\'t clash', () async {
      final output = await _generated('''
class Location(final String path);

class Paths(final String root) {
  @ConfigSchema()
  Location location(String path) => Location(root + path);
}

class Mirrors(final String root) {
  @ConfigSchema()
  Location location(String path) => Location(root + path);
}
''');

      expect(output, _code(r'extension $PathsReaders on Paths {'));
      expect(output, _code(r'extension $MirrorsReaders on Mirrors {'));
    });

    test('instance readers only serve their own class', () async {
      final error = await _errorOf('instance_readers_only_serve_their_own_class');

      expect(error, contains(
        'at (Location): Paths.location in package:a/schema.dart is an instance reader, so only schemas on Paths can use it',
      ));
      expect(error, contains(
        "port (int): reader 'port' (Paths.ports in package:a/schema.dart) is an instance reader, "
        'so only schemas on Paths can use it',
      ));
    });

    test('instance readers clash with unnamed readers that aren\'t instance members', () async {
      final error = await _errorOf('instance_readers_clash_with_unnamed_readers');

      expect(error, contains(
        'multiple unnamed readers for Location: location in package:a/schema.dart, Paths.location in package:a/schema.dart',
      ));
    });
  });

  group('uniqueness', () {
    test('unnamed readers for one type clash', () async {
      final error = await _errorOf('unnamed_readers_for_one_type_clash');

      expect(error, contains(
        'multiple unnamed readers for Inner: Inner in package:a/schema.dart, innerReader in package:a/schema.dart; '
        'either remove redundant @ConfigSchema annotations or give them names to uniquely identify them',
      ));
    });

    test('a class and a function schema clash when unnamed', () async {
      final error = await _errorOf('a_class_and_a_function_schema_clash_when_unnamed');

      expect(error, contains('multiple unnamed readers for Server: Server in package:a/schema.dart, localServer in package:a/schema.dart'));
    });

    test('unnamed readers clash with built-ins', () async {
      final error = await _errorOf('unnamed_readers_clash_with_built_ins');

      expect(error, contains(
        'multiple unnamed readers for int: ConfigReader.integer (built in), parsePort in package:a/schema.dart, '
        'lenientInt in package:a/schema.dart; '
        'either remove redundant @ConfigSchema annotations or give them names to uniquely identify them',
      ));
    });

    test('generated names clash with declared readers', () async {
      final error = await _errorOf('generated_names_clash_with_declared_readers');

      expect(error, contains(r'$ServerReader is declared by multiple readers: Server in package:a/schema.dart, $ServerReader in package:a/schema.dart'));
    });

    test('generated names clash across types', () async {
      final error = await _errorOf('generated_names_clash_across_types');

      expect(error, contains(r'$AReader$bReader$c is declared by multiple readers'));
    });
  });

  group('resolution errors', () {
    test('built-in readers compete with other defaults', () async {
      final error = await _errorOf('built_in_readers_compete_with_other_defaults');

      expect(error, contains('value (int): multiple readers in scope: ConfigReader.integer, lenientInt'));
    });

    test('a class schema and a given reader for the same type are ambiguous', () async {
      final error = await _errorOf('a_class_schema_and_a_given_reader_for_the_same_type_are_ambiguous');

      expect(error, contains(r'inner (Inner): multiple readers in scope: $InnerReader, innerReader'));
    });

    test('problems are reported by the library that has them', () async {
      final result = await _buildFixture('problems_are_reported_by_the_library_that_has_them');

      expect(result.errors.single, contains('package:a/readers.dart'));
      expect(
        result.readerWriter.testing.exists(AssetId('a', '.dart_tool/build/generated/a/lib/schema.config_reader.g.part')),
        isTrue,
      );
    });

    test('problems in a library are reported together', () async {
      final error = await _errorOf('problems_in_a_library_are_reported_together');

      expect(error, contains('2 @ConfigSchema problems'));
      expect(error, contains('@ConfigSchema must annotate a class, a constructor, a ConfigReader<T>'));
      expect(error, contains('@ConfigSchema must annotate a class, a constructor, a builder function, or a reader'));
    });

    test('a reader declared elsewhere is suggested', () async {
      final error = await _errorOf('a_reader_declared_elsewhere_is_suggested');

      expect(error, contains('Uses: 2 parameters have no reader'));
      expect(error, contains('timeout (Seconds): not in scope; found secondsReader in package:a/readers.dart, import it here'));
      expect(error, contains('other (Object): annotate the type or a ConfigReader<Object> with @ConfigSchema'));
    });

    test('two readers in scope are ambiguous', () async {
      final error = await _errorOf('two_readers_in_scope_are_ambiguous');

      expect(error, contains('timeout (Seconds): multiple readers in scope: one, two'));
    });
  });
}
