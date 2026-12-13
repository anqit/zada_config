import 'package:build/build.dart';
import 'package:test/test.dart';

import 'helpers.dart';

void main() {
  final inputs = Inputs('errors');

  group('annotation misuse', () {
    inputs.error('@ConfigReadable outside a class', (error) {
      expect(error, contains('@ConfigReadable must annotate a class, an enum, a constructor, a builder function, or a reader'));
    });

    inputs.error("@ConfigReadable on a constructor that isn't a class's", (error) {
      expect(error, contains('package:a/input.dart:9:9: @ConfigReadable can only use constructors of classes, not of Mode'));
      expect(error, contains('package:a/input.dart:14:8: @ConfigReadable can only use constructors of classes, not of Port'));
    });

    inputs.error('@ConfigReadable on an abstract class without a factory', (error) {
      expect(error, contains('@ConfigReadable class Base needs a primary, unnamed, or a single constructor'
          ' (factories only, since Base is abstract)'));
    });

    inputs.error('@ConfigReadable on a generative constructor of an abstract class', (error) {
      expect(error, contains('@ConfigReadable on abstract class Base needs a factory constructor'));
    });

    inputs.error('invalid reader names', (error) {
      expect(error, contains("reader name 'not-valid' must be a valid Dart identifier"));
    });

    inputs.error('@ConfigName and @ConfigField outside a builder', (error) {
      expect(error, contains('2 @ConfigReadable problems'));
      expect(error, contains('@ConfigName must annotate a parameter of a @ConfigReadable constructor or function'));
      expect(error, contains('@ConfigField must annotate a parameter of a @ConfigReadable constructor or function'));
    });

    inputs.error('@ConfigName and @ConfigField on an unannotated constructor of a readable class', (error) {
      expect(error, contains('2 @ConfigReadable problems'));
      expect(error, contains('@ConfigName must annotate a parameter of a @ConfigReadable constructor or function'));
      expect(error, contains('@ConfigField must annotate a parameter of a @ConfigReadable constructor or function'));
    });

    inputs.error('@ConfigReadable applied twice', (error) {
      expect(error, contains('@ConfigReadable can only be applied once'));
    });

    inputs.error('@ConfigName and @ConfigField applied twice', (error) {
      expect(error, contains('@ConfigName can only be applied once'));
      expect(error, contains('@ConfigField can only be applied once'));
    });
  });

  group('uniqueness', () {
    inputs.error('unnamed readers for one type clash', (error) {
      expect(error, contains(
        'multiple unnamed readers for Inner: Inner in package:a/input.dart, innerReader in package:a/input.dart; '
        'either remove redundant @ConfigReadable annotations or give them names to uniquely identify them',
      ));
    });

    inputs.error('a class and a function builder clash when unnamed', (error) {
      expect(error, contains('multiple unnamed readers for Server: Server in package:a/input.dart, localServer in package:a/input.dart'));
    });

    inputs.error('unnamed readers clash with built-ins', (error) {
      expect(error, contains(
        'multiple unnamed readers for int: ConfigReader.integer (built in), parsePort in package:a/input.dart, '
        'lenientInt in package:a/input.dart; '
        'either remove redundant @ConfigReadable annotations or give them names to uniquely identify them',
      ));
    });

    inputs.error('generated names clash with declared readers', (error) {
      expect(error, contains(r'$ServerReader is declared by multiple readers: Server in package:a/input.dart, $ServerReader in package:a/input.dart'));
    });

    inputs.error('generated names clash across types', (error) {
      expect(error, contains(r'$AReader$bReader$c is declared by multiple readers'));
    });
  });

  group('resolution errors', () {
    inputs.error('built-in readers compete with other defaults', (error) {
      expect(error, contains('value (int): multiple readers in scope: ConfigReader.integer, lenientInt'));
    });

    inputs.error('a class builder and a given reader for the same type are ambiguous', (error) {
      expect(error, contains(r'inner (Inner): multiple readers in scope: $InnerReader, innerReader'));
    });

    inputs.build('problems are reported by the library that has them', (result) {
      expect(result.errors.single, contains('package:a/readers.dart'));
      expect(
        result.readerWriter.testing.exists(AssetId('a', '.dart_tool/build/generated/a/lib/input.config_reader.g.part')),
        isTrue,
      );
    });

    inputs.error('problems in a library are reported together', (error) {
      expect(error, contains('2 @ConfigReadable problems'));
      expect(error, contains('package:a/input.dart:4:5: @ConfigReadable must annotate a class, an enum, a constructor, a ConfigReader<T>'));
      expect(
        error,
        contains('package:a/input.dart:7:7: @ConfigReadable must annotate a class, an enum, a constructor, a builder function, or a reader'),
      );
    });

    inputs.error('a reader declared elsewhere is suggested', (error) {
      expect(error, contains('Uses: 2 parameters have no reader'));
      expect(error, contains('timeout (Seconds): not in scope; found secondsReader in package:a/readers.dart, import it here'));
      expect(error, contains('other (Object): annotate the type or a ConfigReader<Object> with @ConfigReadable'));
    });

    inputs.error('two readers in scope are ambiguous', (error) {
      expect(error, contains('timeout (Seconds): multiple readers in scope: one, two'));
    });
  });
}
