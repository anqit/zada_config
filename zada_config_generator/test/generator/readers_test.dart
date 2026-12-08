import 'package:test/test.dart';

import 'helpers.dart';

void main() {
  group('reader builders', () {
    test('every supported shape', () async {
      final output = await generated('''
class A(final int v);
class B(final int v);
class C(final int v);
class D(final int v);

@ConfigReadable()
final ConfigReader<A> aReader = ConfigReader.integer.map(A.new);

@ConfigReadable()
ConfigReader<B> get bReader => ConfigReader.integer.map(B.new);

@ConfigReadable()
ConfigReader<C> cReader() => ConfigReader.integer.map(C.new);

class Readers {
  @ConfigReadable()
  static ConfigResult<D> readD(ConfigCursor cursor) => cursor.asInteger().map(D.new);
}

@ConfigReadable()
class Uses(final A a, final B b, final C c, final D d);
''');

      expect(output, code("cursor.at('a').read(aReader)"));
      expect(output, code("cursor.at('b').read(bReader)"));
      expect(output, code("cursor.at('c').read(cReader())"));
      expect(output, code("cursor.at('d').read(ConfigReader(Readers.readD))"));
    });

    test('variables and getters of function types have the shape of their type', () async {
      final output = await generated('''
class A(final int v);
class B(final int v);
class C(final int v);
class D(final int v);
class E(final int v);

typedef CursorRead<T> = ConfigResult<T> Function(ConfigCursor cursor);

@ConfigReadable()
final ConfigReader<A> Function() aReader = () => ConfigReader.integer.map(A.new);

@ConfigReadable()
ConfigReader<B> Function() get bReader => () => ConfigReader.integer.map(B.new);

@ConfigReadable()
final ConfigResult<C> Function(ConfigCursor) readC = (cursor) => cursor.asInteger().map(C.new);

@ConfigReadable()
ConfigResult<D> Function(ConfigCursor) get readD => (cursor) => cursor.asInteger().map(D.new);

class Readers {
  @ConfigReadable()
  static final CursorRead<E> readE = (cursor) => cursor.asInteger().map(E.new);
}

@ConfigReadable()
class Uses(final A a, final B b, final C c, final D d, final E e);
''');

      expect(output, code("cursor.at('a').read(aReader())"));
      expect(output, code("cursor.at('b').read(bReader())"));
      expect(output, code("cursor.at('c').read(ConfigReader(readC))"));
      expect(output, code("cursor.at('d').read(ConfigReader(readD))"));
      expect(output, code("cursor.at('e').read(ConfigReader(Readers.readE))"));
    });

    test('a nullable reader is not a reader', () async {
      final result = await buildInput('''
@ConfigReadable()
final ConfigReader<int>? maybeReader = null;
''');

      expect(result.errors.join('\\n'), contains('@ConfigReadable must annotate a class, an enum, a constructor, a ConfigReader<T>'));
    });

    test('builder types are written the way the library refers to them', () async {
      final output = await generated(
        '''
import 'inner.dart' as i;

typedef Inners = Map<String, (i.Inner, { int? count })>;

@ConfigReadable()
i.Inner buildInner(int value) => i.Inner(value);

@ConfigReadable()
List<i.Inner>? maybeInners(int count) => null;

@ConfigReadable()
Inners buildInners(int count) => {};
''',
        { 'inner.dart': 'class Inner(final int value);\n' },
      );

      expect(output, code(r'final ConfigReader<i.Inner> $InnerReader'));
      expect(output, code(r'final ConfigReader<List<i.Inner>?> $ListReader'));
      expect(output, code(r'final ConfigReader<Map<String, (i.Inner, {int? count})>> $MapReader'));
    });

    test('readers from prefixed imports keep the prefix', () async {
      final output = await generated(
        '''
import 'readers.dart' as r;

@ConfigReadable()
class Uses(final r.Seconds timeout);
''',
        {
          'readers.dart': '''
import 'package:zada_config/zada_config.dart';

class Seconds(final int value);

@ConfigReadable()
final ConfigReader<Seconds> secondsReader = ConfigReader.integer.map(Seconds.new);
''',
        },
      );

      expect(output, code("cursor.at('timeout').read(r.secondsReader)"));
    });

    test('named readers are selected by @ConfigField', () async {
      final output = await generated('''
class Seconds(final int value);
class Base();
class Derived() extends Base;

@ConfigReadable(name: 'seconds')
final ConfigReader<Seconds> secondsReader = ConfigReader.integer.map(Seconds.new);

@ConfigReadable(name: 'derived')
ConfigResult<Derived> readDerived(ConfigCursor cursor) => cursor.asInteger().map((_) => Derived());

@ConfigReadable()
class Uses(
  @ConfigName('TIMEOUT') @ConfigField(reader: 'seconds') final Seconds timeout,
  @ConfigField(reader: 'seconds') final Seconds? delay,
  @ConfigField(reader: 'derived') final Base base,
);
''');

      expect(output, code("cursor.at('TIMEOUT').read(secondsReader)"));
      expect(output, code("cursor.at('delay').read(secondsReader.nullable)"));
      expect(output, code("cursor.at('base').read(ConfigReader(readDerived))"));
    });

    test('named readers are never used implicitly', () async {
      final error = await errorOf('named_readers_are_never_used_implicitly');

      expect(error, contains(
        'timeout (Seconds): no default reader; named readers in scope: seconds, millis - pick one with @ConfigField(reader: ...)',
      ));
    });

    test('a named reader alongside a default', () async {
      final output = await generated('''
class Seconds(final int value);

@ConfigReadable()
final ConfigReader<Seconds> secondsReader = ConfigReader.integer.map(Seconds.new);

@ConfigReadable(name: 'millis')
final ConfigReader<Seconds> millisReader = ConfigReader.integer.map((ms) => Seconds(ms ~/ 1000));

@ConfigReadable()
class Uses(final Seconds timeout, @ConfigField(reader: 'millis') final Seconds delay);
''');

      expect(output, code("cursor.at('timeout').read(secondsReader)"));
      expect(output, code("cursor.at('delay').read(millisReader)"));
    });

    test('unknown and mistyped names are reported', () async {
      final error = await errorOf('unknown_and_mistyped_names_are_reported');

      expect(error, contains("label (String): reader 'count' (countReader in package:a/input.dart) reads int, not String"));
      expect(error, contains(
        "value (int): reader 'elsewhere' is not in scope; found elsewhereReader in package:a/readers.dart, import it here",
      ));
      expect(error, contains("other (int): no @ConfigReadable(name: 'nowhere') found"));
    });

    test('names must be unique', () async {
      final error = await errorOf('names_must_be_unique');

      expect(error, contains("reader name 'count' is used by multiple readers: one in package:a/input.dart, two in package:a/input.dart"));
    });

    test('names must be unique across imports', () async {
      final error = await errorOf('names_must_be_unique_across_imports');

      expect(error, contains("reader name 'count' is used by multiple readers"));
    });

    test('nullable defaults only serve fields that accept null', () async {
      final output = await generated('''
class Seconds(final int value);

@ConfigReadable()
final ConfigReader<Seconds?> optionalSeconds = ConfigReader.integer.map((s) => s == 0 ? null : Seconds(s));

@ConfigReadable()
class Uses(final Seconds? timeout);
''');

      expect(output, code("cursor.at('timeout').read(optionalSeconds.nullable)"));

      final error = await errorOf('nullable_defaults_only_serve_fields_that_accept_null');

      expect(error, contains('timeout (Seconds): annotate the type or a ConfigReader<Seconds> with @ConfigReadable'));
      expect(error, contains('delay (Seconds): annotate the type or a ConfigReader<Seconds> with @ConfigReadable'));
    });

    test('nullable fields prefer a nullable default and fall back to a non-null one', () async {
      final output = await generated('''
class Seconds(final int value);
class Millis(final int value);

@ConfigReadable()
final ConfigReader<Seconds> seconds = ConfigReader.integer.map(Seconds.new);

@ConfigReadable()
final ConfigReader<Seconds?> optionalSeconds = ConfigReader.integer.map((s) => s == 0 ? null : Seconds(s));

@ConfigReadable()
final ConfigReader<Millis> millis = ConfigReader.integer.map(Millis.new);

@ConfigReadable()
class Uses(final Seconds required, final Seconds? optional, final Millis? fallback);
''');

      expect(output, code("cursor.at('required').read(seconds)"));
      expect(output, code("cursor.at('optional').read(optionalSeconds.nullable)"));
      expect(output, code("cursor.at('fallback').read(millis.nullable)"));
    });

    test('named nullable readers need a field that accepts null', () async {
      final output = await generated('''
@ConfigReadable(name: 'port')
final ConfigReader<int?> portReader = ConfigReader.integer.map((p) => p == 0 ? null : p);

@ConfigReadable()
class Uses(@ConfigField(reader: 'port') final int? port);
''');

      expect(output, code("cursor.at('port').read(portReader.nullable)"));

      final error = await errorOf('named_nullable_readers_need_a_field_that_accepts_null');

      expect(error, contains("port (int): reader 'port' (portReader in package:a/input.dart) reads int?, not int"));
      expect(error, contains("fallback (int): reader 'port' (portReader in package:a/input.dart) reads int?, not int"));
    });

    test('an unsupported shape fails even when unused', () async {
      final error = await errorOf('an_unsupported_shape_fails_even_when_unused');

      expect(error, contains('@ConfigReadable must annotate a class, an enum, a constructor, a ConfigReader<T>'));
    });

    test('instance members of extensions are rejected', () async {
      final error = await errorOf('instance_members_of_extensions_are_rejected');

      expect(error, contains("@ConfigReadable can't be used on instance members of an extension; make it static"));
    });
  });

  group('instance readers', () {
    test('instance methods and readers generate getters in an extension', () async {
      final output = await generated('''
class Location(final String path);

class Mount(final Location at, final int port, final String host, final int size, final bool flag);

class Paths(final String root) {
  @ConfigReadable()
  Location location(String path) => Location(root + path);

  @ConfigReadable(name: 'port')
  final ConfigReader<int> ports = ConfigReader.integer;

  @ConfigReadable(name: 'host')
  ConfigReader<String> get hosts => ConfigReader.string;

  @ConfigReadable(name: 'size')
  ConfigReader<int> sizes() => ConfigReader.integer;

  @ConfigReadable(name: 'flag')
  ConfigResult<bool> flag(ConfigCursor cursor) => cursor.read(ConfigReader.boolean);

  @ConfigReadable()
  Mount mount(
    Location at,
    @ConfigField(reader: 'port') int port,
    @ConfigField(reader: 'host') String host,
    @ConfigField(reader: 'size') int size,
    @ConfigField(reader: 'flag') bool flag,
  ) => Mount(at, port, host, size, flag);
}

@ConfigReadable()
class Other(final int n);
''');

      expect(output, code(r'extension $PathsReaders on Paths {'));
      expect(output, code(r'ConfigReader<Location> get $LocationReader => ConfigReader.configMap.mapResultWithCursor((cursor, _) {'));
      expect(output, code(r'this.location($path)'));
      expect(output, code(r'ConfigReader<Mount> get $MountReader => ConfigReader.configMap.mapResultWithCursor((cursor, _) {'));
      expect(output, code(r"cursor.at('at').read(this.$LocationReader)"));
      expect(output, code(r"cursor.at('port').read(this.ports)"));
      expect(output, code(r"cursor.at('host').read(this.hosts)"));
      expect(output, code(r"cursor.at('size').read(this.sizes())"));
      expect(output, code(r"cursor.at('flag').read(ConfigReader(this.flag))"));
      expect(output, code(r'this.mount($at, $port, $host, $size, $flag)'));
      expect(output, code(r'final ConfigReader<Other> $OtherReader = ConfigReader.configMap.mapResultWithCursor((cursor, _) {'));
    });

    test('instance readers of generic classes can use the type parameters', () async {
      final output = await generated('''
class Port(final int number);

class Box<T extends Object, U>(final ConfigReader<T> items, final U tag) {
  @ConfigReadable()
  ConfigReader<T> get item => items;

  @ConfigReadable()
  Box<T, U> rebuild(T first, T? second, List<T> rest) => this;

  @ConfigReadable()
  Port port(int number) => Port(number);
}
''');

      expect(output, code(r'extension $BoxReaders<T extends Object, U> on Box<T, U> {'));
      expect(output, code(r'ConfigReader<Box<T, U>> get $BoxReader => ConfigReader.configMap.mapResultWithCursor('));
      expect(output, code(r"cursor.at('first').read(this.item)"));
      expect(output, code(r"cursor.at('second').read(this.item.nullable)"));
      expect(output, code(r"cursor.at('rest').read(ConfigReader.listOf(this.item))"));
      expect(output, code(r'ConfigReader<Port> get $PortReader => ConfigReader.configMap.mapResultWithCursor('));
    });

    test('a type parameter without a reader is missing like any other type', () async {
      final result = await buildInput('''
class Box<T>(final T value) {
  @ConfigReadable()
  Box<T> rebuild(T value) => Box(value);
}
''');

      expect(result.errors.single, contains('value (T): annotate the type or a ConfigReader<T> with @ConfigReadable'));
    });

    test('unnamed instance readers of different classes don\'t clash', () async {
      final output = await generated('''
class Location(final String path);

class Paths(final String root) {
  @ConfigReadable()
  Location location(String path) => Location(root + path);
}

class Mirrors(final String root) {
  @ConfigReadable()
  Location location(String path) => Location(root + path);
}
''');

      expect(output, code(r'extension $PathsReaders on Paths {'));
      expect(output, code(r'extension $MirrorsReaders on Mirrors {'));
    });

    test('instance readers only serve their own class', () async {
      final error = await errorOf('instance_readers_only_serve_their_own_class');

      expect(error, contains(
        'at (Location): Paths.location in package:a/input.dart is an instance reader, so only builders on Paths can use it',
      ));
      expect(error, contains(
        "port (int): reader 'port' (Paths.ports in package:a/input.dart) is an instance reader, "
        'so only builders on Paths can use it',
      ));
    });

    test('instance readers shadow readers that aren\'t instance members', () async {
      final output = await generated('''
class Location(final String path);

class Mount(final Location at, final int port);

@ConfigReadable()
Location location(String path) => Location(path);

class Paths(final String root) {
  @ConfigReadable()
  Location location(String path) => Location(root + path);

  @ConfigReadable()
  ConfigReader<int> get ports => ConfigReader.integer;

  @ConfigReadable()
  Mount mount(Location at, int port) => Mount(at, port);
}

@ConfigReadable()
class Site(final Location home, final int port);
''');

      expect(output, code(r"cursor.at('at').read(this.$LocationReader)"));
      expect(output, code(r"cursor.at('port').read(this.ports)"));
      expect(output, code(r"cursor.at('home').read($LocationReader)"));
      expect(output, code(r"cursor.at('port').read(ConfigReader.integer)"));
    });

    test('unnamed instance readers of one class clash', () async {
      final error = await errorOf('unnamed_instance_readers_of_one_class_clash');

      expect(error, contains(
        'multiple unnamed readers for Location: Paths.location in package:a/input.dart, Paths.locations in package:a/input.dart',
      ));
    });
  });
}
