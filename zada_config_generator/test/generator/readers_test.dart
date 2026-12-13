import 'package:test/test.dart';

import 'helpers.dart';

void main() {
  final inputs = Inputs('readers');

  group('reader builders', () {
    inputs.output('every supported shape', (output) {
      expect(output, code("cursor.at('a').read(aReader)"));
      expect(output, code("cursor.at('b').read(bReader)"));
      expect(output, code("cursor.at('c').read(cReader())"));
      expect(output, code("cursor.at('d').read(ConfigReader(Readers.readD))"));
    });

    inputs.output('variables and getters of function types have the shape of their type', (output) {
      expect(output, code("cursor.at('a').read(aReader())"));
      expect(output, code("cursor.at('b').read(bReader())"));
      expect(output, code("cursor.at('c').read(ConfigReader(readC))"));
      expect(output, code("cursor.at('d').read(ConfigReader(readD))"));
      expect(output, code("cursor.at('e').read(ConfigReader(Readers.readE))"));
    });

    inputs.error('a nullable reader is not a reader', (error) {
      expect(error, contains('@ConfigReadable must annotate a class, an enum, a constructor, a ConfigReader<T>'));
    });

    inputs.output('builder types are written the way the library refers to them', (output) {
      expect(output, code(r'final ConfigReader<i.Inner> $InnerReader'));
      expect(output, code(r'final ConfigReader<List<i.Inner>?> $ListReader'));
      expect(output, code(r'final ConfigReader<Map<String, (i.Inner, {int? count})>> $MapReader'));
    });

    inputs.output('readers from prefixed imports keep the prefix', (output) {
      expect(output, code("cursor.at('timeout').read(r.secondsReader)"));
    });

    inputs.output('named readers are selected by @ConfigField', (output) {
      expect(output, code("cursor.at('TIMEOUT').read(secondsReader)"));
      expect(output, code("cursor.at('delay').read(secondsReader.nullable)"));
      expect(output, code("cursor.at('base').read(ConfigReader(readDerived))"));
    });

    inputs.error('named readers are never used implicitly', (error) {
      expect(error, contains(
        'timeout (Seconds): no default reader; named readers in scope: seconds, millis - pick one with @ConfigField(reader: ...)',
      ));
    });

    inputs.output('a named reader alongside a default', (output) {
      expect(output, code("cursor.at('timeout').read(secondsReader)"));
      expect(output, code("cursor.at('delay').read(millisReader)"));
    });

    inputs.error('unknown and mistyped names are reported', (error) {
      expect(error, contains("label (String): reader 'count' (countReader in package:a/input.dart) reads int, not String"));
      expect(error, contains(
        "value (int): reader 'elsewhere' is not in scope; found elsewhereReader in package:a/readers.dart, import it here",
      ));
      expect(error, contains("other (int): no @ConfigReadable(name: 'nowhere') found"));
    });

    inputs.error('names must be unique', (error) {
      expect(error, contains("reader name 'count' is used by multiple readers: one in package:a/input.dart, two in package:a/input.dart"));
    });

    inputs.error('names must be unique across imports', (error) {
      expect(error, contains("reader name 'count' is used by multiple readers"));
    });

    inputs.output('nullable defaults serve fields that accept null', (output) {
      expect(output, code("cursor.at('timeout').read(optionalSeconds.nullable)"));
    });

    inputs.error('nullable defaults only serve fields that accept null', (error) {
      expect(error, contains('timeout (Seconds): annotate the type or a ConfigReader<Seconds> with @ConfigReadable'));
      expect(error, contains('delay (Seconds): annotate the type or a ConfigReader<Seconds> with @ConfigReadable'));
    });

    inputs.output('nullable fields prefer a nullable default and fall back to a non-null one', (output) {
      expect(output, code("cursor.at('required').read(seconds)"));
      expect(output, code("cursor.at('optional').read(optionalSeconds.nullable)"));
      expect(output, code("cursor.at('fallback').read(millis.nullable)"));
    });

    inputs.output('named nullable readers serve fields that accept null', (output) {
      expect(output, code("cursor.at('port').read(portReader.nullable)"));
    });

    inputs.error('named nullable readers need a field that accepts null', (error) {
      expect(error, contains("port (int): reader 'port' (portReader in package:a/input.dart) reads int?, not int"));
      expect(error, contains("fallback (int): reader 'port' (portReader in package:a/input.dart) reads int?, not int"));
    });

    inputs.error('an unsupported shape fails even when unused', (error) {
      expect(error, contains('@ConfigReadable must annotate a class, an enum, a constructor, a ConfigReader<T>'));
    });

    inputs.error('instance members of extensions are rejected', (error) {
      expect(error, contains("@ConfigReadable can't be used on instance members of an extension; make it static"));
    });
  });

  group('instance readers', () {
    inputs.output('instance methods and readers generate getters in an extension', (output) {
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

    inputs.output('instance readers of generic classes can use the type parameters', (output) {
      expect(output, code(r'extension $BoxReaders<T extends Object, U> on Box<T, U> {'));
      expect(output, code(r'ConfigReader<Box<T, U>> get $BoxReader => ConfigReader.configMap.mapResultWithCursor('));
      expect(output, code(r"cursor.at('first').read(this.item)"));
      expect(output, code(r"cursor.at('second').read(this.item.nullable)"));
      expect(output, code(r"cursor.at('rest').read(ConfigReader.listOf(this.item))"));
      expect(output, code(r'ConfigReader<Port> get $PortReader => ConfigReader.configMap.mapResultWithCursor('));
    });

    inputs.build('a type parameter without a reader is missing like any other type', (result) {
      expect(result.errors.single, contains('value (T): annotate the type or a ConfigReader<T> with @ConfigReadable'));
    });

    inputs.output('unnamed instance readers of different classes don\'t clash', (output) {
      expect(output, code(r'extension $PathsReaders on Paths {'));
      expect(output, code(r'extension $MirrorsReaders on Mirrors {'));
    });

    inputs.error('instance readers only serve their own class', (error) {
      expect(error, contains(
        'at (Location): Paths.location in package:a/input.dart is an instance reader, so only builders on Paths can use it',
      ));
      expect(error, contains(
        "port (int): reader 'port' (Paths.ports in package:a/input.dart) is an instance reader, "
        'so only builders on Paths can use it',
      ));
    });

    inputs.output('instance readers shadow readers that aren\'t instance members', (output) {
      expect(output, code(r"cursor.at('at').read(this.$LocationReader)"));
      expect(output, code(r"cursor.at('port').read(this.ports)"));
      expect(output, code(r"cursor.at('home').read($LocationReader)"));
      expect(output, code(r"cursor.at('port').read(ConfigReader.integer)"));
    });

    inputs.error('unnamed instance readers of one class clash', (error) {
      expect(error, contains(
        'multiple unnamed readers for Location: Paths.location in package:a/input.dart, Paths.locations in package:a/input.dart',
      ));
    });
  });
}
