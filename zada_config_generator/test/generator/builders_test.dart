import 'package:test/test.dart';

import 'helpers.dart';

void main() {
  final inputs = Inputs('builders');

  group('generated readers', () {
    inputs.output('are public, or private for private classes', (output) {
      expect(output, code(r'final ConfigReader<Public> $PublicReader = '));
      expect(output, code(r'final ConfigReader<_Private> _$_PrivateReader = '));
    });

    inputs.output('are the default for nested builders without a reader hook', (output) {
      expect(output, code(r"cursor.at('inner').read(i.$InnerReader)"));
      expect(output, code(r"cursor.at('local').read(_$_LocalReader)"));
    });

    inputs.output('follow exports', (output) {
      expect(output, code(r"cursor.at('inner').read($InnerReader)"));
    });

    inputs.error('hidden by combinators are reported', (error) {
      expect(error, contains(
        r'inner (Inner): not in scope; found Inner in package:a/inner.dart, import it here',
      ));
      expect(error, contains(r'other (Other): not in scope; found Other in package:a/other.dart'));
    });
  });

  group('named builders', () {
    inputs.output('a class can have a default and named constructor builders', (output) {
      expect(output, code(r'final ConfigReader<Endpoint> $EndpointReader = '));
      expect(output, code(r'final ConfigReader<Endpoint> $EndpointReader$url = '));
      expect(output, code(r"cursor.at('url').read(ConfigReader.string)"));
      expect(output, code(r"cursor.at('api').read($EndpointReader)"));
      expect(output, code(r"cursor.at('auth').read($EndpointReader$url.nullable)"));
    });

    inputs.error('a named class builder has no default', (error) {
      expect(error, contains('inner (Inner): no default reader; named readers in scope: inner'));
    });

    inputs.output('named builders from other libraries keep the prefix', (output) {
      expect(output, code(r"cursor.at('inner').read(i.$InnerReader$compact)"));
    });

    inputs.output('a class and its chosen constructor can both be annotated when distinguishable', (output) {
      expect(output, code(r'final ConfigReader<Inner> $InnerReader = '));
      expect(output, code(r'final ConfigReader<Inner> $InnerReader$other = '));
    });

    inputs.error('a class and its chosen constructor clash when both are unnamed', (error) {
      expect(error, contains('multiple unnamed readers for Inner: Inner in package:a/input.dart, Inner in package:a/input.dart'));
    });

    inputs.error('a class and its chosen constructor clash when they share a name', (error) {
      expect(error, contains("reader name 'same' is used by multiple readers"));
    });

    inputs.error('named constructor builders cannot share a name', (error) {
      expect(error, contains("reader name 'same' is used by multiple readers"));
    });

    inputs.error('builder names clash with reader names', (error) {
      expect(error, contains("reader name 'count' is used by multiple readers"));
    });
  });

  group('constructors', () {
    inputs.output('an annotated constructor is used over the default', (output) {
      expect(output, code('Choice.fromText(\$text)'));
    });

    inputs.error('only one unnamed builder per class', (error) {
      expect(error, contains(
        'multiple unnamed readers for Choice: Choice.a in package:a/input.dart, Choice.b in package:a/input.dart; '
        'either remove redundant @ConfigReadable annotations or give them names to uniquely identify them',
      ));
    });

    inputs.error('several constructors need an annotation, even if only one is generative', (error) {
      expect(error, contains('@ConfigReadable class Token needs a primary, unnamed, or a single constructor'));
    });

    inputs.output('an abstract class uses its factory over a generative constructor', (output) {
      expect(output, code('Base.parse(\$raw)'));
    });

    inputs.output('an abstract class uses its unnamed redirecting factory', (output) {
      expect(output, code('Server(\$host)'));
    });

    inputs.output("a sealed class's annotated factory builds it", (output) {
      expect(output, code('Shape(\$sides)'));
    });
  });

  group('function builders', () {
    inputs.output('top-level functions and static methods build builders', (output) {
      expect(output, code(r'final ConfigReader<Server> $ServerReader = ConfigReader.configMap.mapResultWithCursor((cursor, _) {'));
      expect(output, code(r'localServer($port)'));
      expect(output, code(r'final ConfigReader<Server> $ServerReader$remote = ConfigReader.configMap.mapResultWithCursor((cursor, _) {'));
      expect(output, code(r'Servers.remote($host, $port)'));
      expect(output, code(r"cursor.at('local').read($ServerReader)"));
      expect(output, code(r"cursor.at('remote').read($ServerReader$remote)"));
    });

    inputs.output('a nullable builder generates a nullable reader', (output) {
      expect(output, code(r'final ConfigReader<Server?> $ServerReader = ConfigReader.configMap.mapResultWithCursor((cursor, _) {'));
      expect(output, code(r"cursor.at('backup').read($ServerReader.optional)"));
    });

    inputs.error('generic classes and functions are rejected', (error) {
      expect(error, contains("@ConfigReadable can't generate a reader for generic Box"));
      expect(error, contains("@ConfigReadable can't generate a reader from generic listOf"));
    });

    inputs.error('builders must be synchronous and return a class type', (error) {
      expect(error, contains('@ConfigReadable builder fetchServer must be synchronous'));
      expect(error, contains('@ConfigReadable builder pair must return a class type, not (String, int)'));
    });

    inputs.error('members of an unnamed extension are rejected', (error) {
      expect(error, contains("@ConfigReadable can't be used on members of an unnamed extension; name the extension"));
    });
  });
}
