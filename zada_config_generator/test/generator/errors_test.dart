import 'package:build/build.dart';
import 'package:test/test.dart';

import 'helpers.dart';

void main() {
  group('annotation misuse', () {
    test('@ConfigReadable outside a class', () async {
      final error = await errorOf('configreadable_outside_a_class');

      expect(error, contains('@ConfigReadable must annotate a class, an enum, a constructor, a builder function, or a reader'));
    });

    test("@ConfigReadable on a constructor that isn't a class's", () async {
      final error = await errorOf('configreadable_on_a_constructor_that_isnt_a_classs');

      expect(error, contains('package:a/input.dart:9:9: @ConfigReadable can only use constructors of classes, not of Mode'));
      expect(error, contains('package:a/input.dart:14:8: @ConfigReadable can only use constructors of classes, not of Port'));
    });

    test('@ConfigReadable on an abstract class without a factory', () async {
      final error = await errorOf('configreadable_on_an_abstract_class_without_a_factory');

      expect(error, contains('@ConfigReadable class Base needs a primary, unnamed, or a single constructor'
          ' (factories only, since Base is abstract)'));
    });

    test('@ConfigReadable on a generative constructor of an abstract class', () async {
      final error = await errorOf('configreadable_on_a_generative_constructor_of_an_abstract_class');

      expect(error, contains('@ConfigReadable on abstract class Base needs a factory constructor'));
    });

    test('invalid reader names', () async {
      final error = await errorOf('invalid_reader_names');

      expect(error, contains("reader name 'not-valid' must be a valid Dart identifier"));
    });

    test('@ConfigName and @ConfigField outside a builder', () async {
      final error = await errorOf('name_and_field_outside_a_builder');

      expect(error, contains('2 @ConfigReadable problems'));
      expect(error, contains('@ConfigName must annotate a parameter of a @ConfigReadable constructor or function'));
      expect(error, contains('@ConfigField must annotate a parameter of a @ConfigReadable constructor or function'));
    });

    test('@ConfigName and @ConfigField on an unannotated constructor of a readable class', () async {
      final error = await errorOf('name_and_field_on_an_unannotated_constructor_of_a_readable_class');

      expect(error, contains('2 @ConfigReadable problems'));
      expect(error, contains('@ConfigName must annotate a parameter of a @ConfigReadable constructor or function'));
      expect(error, contains('@ConfigField must annotate a parameter of a @ConfigReadable constructor or function'));
    });

    test('@ConfigReadable applied twice', () async {
      final error = await errorOf('configreadable_applied_twice');

      expect(error, contains('@ConfigReadable can only be applied once'));
    });

    test('@ConfigName and @ConfigField applied twice', () async {
      final error = await errorOf('name_and_field_applied_twice');

      expect(error, contains('@ConfigName can only be applied once'));
      expect(error, contains('@ConfigField can only be applied once'));
    });
  });

  group('uniqueness', () {
    test('unnamed readers for one type clash', () async {
      final error = await errorOf('unnamed_readers_for_one_type_clash');

      expect(error, contains(
        'multiple unnamed readers for Inner: Inner in package:a/input.dart, innerReader in package:a/input.dart; '
        'either remove redundant @ConfigReadable annotations or give them names to uniquely identify them',
      ));
    });

    test('a class and a function builder clash when unnamed', () async {
      final error = await errorOf('a_class_and_a_function_builder_clash_when_unnamed');

      expect(error, contains('multiple unnamed readers for Server: Server in package:a/input.dart, localServer in package:a/input.dart'));
    });

    test('unnamed readers clash with built-ins', () async {
      final error = await errorOf('unnamed_readers_clash_with_built_ins');

      expect(error, contains(
        'multiple unnamed readers for int: ConfigReader.integer (built in), parsePort in package:a/input.dart, '
        'lenientInt in package:a/input.dart; '
        'either remove redundant @ConfigReadable annotations or give them names to uniquely identify them',
      ));
    });

    test('generated names clash with declared readers', () async {
      final error = await errorOf('generated_names_clash_with_declared_readers');

      expect(error, contains(r'$ServerReader is declared by multiple readers: Server in package:a/input.dart, $ServerReader in package:a/input.dart'));
    });

    test('generated names clash across types', () async {
      final error = await errorOf('generated_names_clash_across_types');

      expect(error, contains(r'$AReader$bReader$c is declared by multiple readers'));
    });
  });

  group('resolution errors', () {
    test('built-in readers compete with other defaults', () async {
      final error = await errorOf('built_in_readers_compete_with_other_defaults');

      expect(error, contains('value (int): multiple readers in scope: ConfigReader.integer, lenientInt'));
    });

    test('a class builder and a given reader for the same type are ambiguous', () async {
      final error = await errorOf('a_class_builder_and_a_given_reader_for_the_same_type_are_ambiguous');

      expect(error, contains(r'inner (Inner): multiple readers in scope: $InnerReader, innerReader'));
    });

    test('problems are reported by the library that has them', () async {
      final result = await buildFixture('problems_are_reported_by_the_library_that_has_them');

      expect(result.errors.single, contains('package:a/readers.dart'));
      expect(
        result.readerWriter.testing.exists(AssetId('a', '.dart_tool/build/generated/a/lib/input.config_reader.g.part')),
        isTrue,
      );
    });

    test('problems in a library are reported together', () async {
      final error = await errorOf('problems_in_a_library_are_reported_together');

      expect(error, contains('2 @ConfigReadable problems'));
      expect(error, contains('package:a/input.dart:4:5: @ConfigReadable must annotate a class, an enum, a constructor, a ConfigReader<T>'));
      expect(
        error,
        contains('package:a/input.dart:7:7: @ConfigReadable must annotate a class, an enum, a constructor, a builder function, or a reader'),
      );
    });

    test('a reader declared elsewhere is suggested', () async {
      final error = await errorOf('a_reader_declared_elsewhere_is_suggested');

      expect(error, contains('Uses: 2 parameters have no reader'));
      expect(error, contains('timeout (Seconds): not in scope; found secondsReader in package:a/readers.dart, import it here'));
      expect(error, contains('other (Object): annotate the type or a ConfigReader<Object> with @ConfigReadable'));
    });

    test('two readers in scope are ambiguous', () async {
      final error = await errorOf('two_readers_in_scope_are_ambiguous');

      expect(error, contains('timeout (Seconds): multiple readers in scope: one, two'));
    });
  });
}
