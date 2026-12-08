import 'package:test/test.dart';

import 'helpers.dart';

void main() {
  group('generated readers', () {
    test('are public, or private for private classes', () async {
      final output = await generated('''
@ConfigReadable()
class Public(final int value);

@ConfigReadable()
class _Private(final int value);
''');

      expect(output, code(r'final ConfigReader<Public> $PublicReader = '));
      expect(output, code(r'final ConfigReader<_Private> _$_PrivateReader = '));
    });

    test('are the default for nested builders without a reader hook', () async {
      final output = await generated(
        '''
import 'inner.dart' as i;

@ConfigReadable()
class _Local(final int value);

@ConfigReadable()
class Outer(final i.Inner inner, final _Local local);
''',
        {
          'inner.dart': '''
import 'package:zada_config/zada_config.dart';

@ConfigReadable()
class Inner(final int value);
''',
        },
      );

      expect(output, code(r"cursor.at('inner').read(i.$InnerReader)"));
      expect(output, code(r"cursor.at('local').read(_$_LocalReader)"));
    });

    test('follow exports', () async {
      final output = await generated(
        '''
import 'barrel.dart';

@ConfigReadable()
class Outer(final Inner inner);
''',
        {
          'barrel.dart': "export 'inner.dart';\n",
          'inner.dart': '''
import 'package:zada_config/zada_config.dart';

@ConfigReadable()
class Inner(final int value);
''',
        },
      );

      expect(output, code(r"cursor.at('inner').read($InnerReader)"));
    });

    test('hidden by combinators are reported', () async {
      final error = await errorOf('hidden_by_combinators_are_reported');

      expect(error, contains(
        r'inner (Inner): not in scope; found Inner in package:a/inner.dart, import it here',
      ));
      expect(error, contains(r'other (Other): not in scope; found Other in package:a/other.dart'));
    });
  });

  group('named builders', () {
    test('a class can have a default and named constructor builders', () async {
      final output = await generated('''
@ConfigReadable()
class Endpoint(final String host, final int port) {
  @ConfigReadable(name: 'url')
  Endpoint.parse(String url) : this(Uri.parse(url).host, Uri.parse(url).port);
}

@ConfigReadable()
class Uses(final Endpoint api, @ConfigField(reader: 'url') final Endpoint? auth);
''');

      expect(output, code(r'final ConfigReader<Endpoint> $EndpointReader = '));
      expect(output, code(r'final ConfigReader<Endpoint> $EndpointReader$url = '));
      expect(output, code(r"cursor.at('url').read(ConfigReader.string)"));
      expect(output, code(r"cursor.at('api').read($EndpointReader)"));
      expect(output, code(r"cursor.at('auth').read($EndpointReader$url.nullable)"));
    });

    test('a named class builder has no default', () async {
      final error = await errorOf('a_named_class_builder_has_no_default');

      expect(error, contains('inner (Inner): no default reader; named readers in scope: inner'));
    });

    test('named builders from other libraries keep the prefix', () async {
      final output = await generated(
        '''
import 'inner.dart' as i;

@ConfigReadable()
class Uses(@ConfigField(reader: 'compact') final i.Inner inner);
''',
        {
          'inner.dart': '''
import 'package:zada_config/zada_config.dart';

class Inner(final int value) {
  @ConfigReadable(name: 'compact')
  Inner.compact(String value) : this(int.parse(value));
}
''',
        },
      );

      expect(output, code(r"cursor.at('inner').read(i.$InnerReader$compact)"));
    });

    test('a class and its chosen constructor can both be annotated when distinguishable', () async {
      final output = await generated('''
@ConfigReadable()
class Inner {
  @ConfigReadable(name: 'other')
  Inner(int value);
}
''');

      expect(output, code(r'final ConfigReader<Inner> $InnerReader = '));
      expect(output, code(r'final ConfigReader<Inner> $InnerReader$other = '));

      final unnamed = await errorOf('class_and_constructor_both_unnamed');

      expect(unnamed, contains('multiple unnamed readers for Inner: Inner in package:a/input.dart, Inner in package:a/input.dart'));

      final clash = await errorOf('class_and_constructor_same_name');

      expect(clash, contains("reader name 'same' is used by multiple readers"));
    });

    test('named constructor builders cannot share a name', () async {
      final error = await errorOf('named_constructor_builders_cannot_share_a_name');

      expect(error, contains("reader name 'same' is used by multiple readers"));
    });

    test('builder names clash with reader names', () async {
      final error = await errorOf('builder_names_clash_with_reader_names');

      expect(error, contains("reader name 'count' is used by multiple readers"));
    });
  });

  group('constructors', () {
    test('an annotated constructor is used over the default', () async {
      final output = await generated('''
class Choice {
  final int value;

  Choice(this.value);

  @ConfigReadable()
  Choice.fromText(String text) : value = int.parse(text);
}
''');

      expect(output, code('Choice.fromText(\$text)'));
    });

    test('only one unnamed builder per class', () async {
      final error = await errorOf('only_one_unnamed_builder_per_class');

      expect(error, contains(
        'multiple unnamed readers for Choice: Choice.a in package:a/input.dart, Choice.b in package:a/input.dart; '
        'either remove redundant @ConfigReadable annotations or give them names to uniquely identify them',
      ));
    });

    test('several constructors need an annotation, even if only one is generative', () async {
      final error = await errorOf('several_constructors_need_an_annotation');

      expect(error, contains('@ConfigReadable class Token needs a primary, unnamed, or a single constructor'));
    });

    test('an abstract class uses its factory over a generative constructor', () async {
      final output = await generated('''
@ConfigReadable()
abstract class Base {
  Base(this.value);

  factory Base.parse(String raw) => _Impl(raw.trim());

  final String value;
}

class _Impl extends Base {
  _Impl(super.value);
}
''');

      expect(output, code('Base.parse(\$raw)'));
    });

    test('an abstract class uses its unnamed redirecting factory', () async {
      final output = await generated('''
@ConfigReadable()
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

      expect(output, code('Server(\$host)'));
    });

    test("a sealed class's annotated factory builds it", () async {
      final output = await generated('''
sealed class Shape {
  @ConfigReadable()
  factory Shape(int sides) => _Polygon(sides);
}

final class _Polygon implements Shape {
  _Polygon(this.sides);

  final int sides;
}
''');

      expect(output, code('Shape(\$sides)'));
    });
  });

  group('function builders', () {
    test('top-level functions and static methods build builders', () async {
      final output = await generated('''
class Server(final String host, final int port);

@ConfigReadable()
Server localServer(int port) => Server('localhost', port);

class Servers {
  @ConfigReadable(name: 'remote')
  static Server remote(String host, int port) => Server(host, port);
}

@ConfigReadable()
class Uses(final Server local, @ConfigField(reader: 'remote') final Server remote);
''');

      expect(output, code(r'final ConfigReader<Server> $ServerReader = ConfigReader.configMap.mapResultWithCursor((cursor, _) {'));
      expect(output, code(r'localServer($port)'));
      expect(output, code(r'final ConfigReader<Server> $ServerReader$remote = ConfigReader.configMap.mapResultWithCursor((cursor, _) {'));
      expect(output, code(r'Servers.remote($host, $port)'));
      expect(output, code(r"cursor.at('local').read($ServerReader)"));
      expect(output, code(r"cursor.at('remote').read($ServerReader$remote)"));
    });

    test('a nullable builder generates a nullable reader', () async {
      final output = await generated('''
class Server(final String host);

@ConfigReadable()
Server? maybeServer([ String? host ]) => host == null ? null : Server(host);

@ConfigReadable()
class Uses([ final Server? backup ]);
''');

      expect(output, code(r'final ConfigReader<Server?> $ServerReader = ConfigReader.configMap.mapResultWithCursor((cursor, _) {'));
      expect(output, code(r"cursor.at('backup').read($ServerReader.optional)"));
    });

    test('generic classes and functions are rejected', () async {
      final error = await errorOf('generic_builders_are_rejected');

      expect(error, contains("@ConfigReadable can't generate a reader for generic Box"));
      expect(error, contains("@ConfigReadable can't generate a reader from generic listOf"));
    });

    test('builders must be synchronous and return a class type', () async {
      final error = await errorOf('builders_must_be_synchronous_and_return_a_class');

      expect(error, contains('@ConfigReadable builder fetchServer must be synchronous'));
      expect(error, contains('@ConfigReadable builder pair must return a class type, not (String, int)'));
    });

    test('members of an unnamed extension are rejected', () async {
      final error = await errorOf('unnamed_extension_members_are_rejected');

      expect(error, contains("@ConfigReadable can't be used on members of an unnamed extension; name the extension"));
    });
  });
}
