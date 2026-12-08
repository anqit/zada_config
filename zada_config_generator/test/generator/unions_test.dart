import 'package:test/test.dart';

import 'helpers.dart';

void main() {
  group('unions', () {
    test('a sealed class reads its variants tagged by key, deriving readers for unannotated ones', () async {
      final output = await generated('''
@ConfigReadable()
sealed class Shape {}

final class Circle(final double radius) extends Shape;

final class Square(final double side) implements Shape;
''');

      expect(output, code(r"final ConfigReader<Circle> _$CircleReader = ConfigReader.configMap"));
      expect(output, code(r"final ConfigReader<Square> _$SquareReader = ConfigReader.configMap"));
      expect(output, code(r"""
final ConfigReader<Shape> $ShapeReader = ConfigReader.tagged({
  'Circle': _$CircleReader,
  'Square': _$SquareReader,
});
"""));
    });

    test('discriminatorKey tags by a field, and @ConfigName replaces a tag without declaring a builder', () async {
      final output = await generated('''
@ConfigReadable(discriminatorKey: 'kind')
sealed class Shape {}

@ConfigName('circle')
final class Circle(final double radius) extends Shape;

final class Square(final double side) extends Shape {
  @ConfigReadable()
  @ConfigName('square')
  factory Square.of(double side) => Square(side * 2);
}
''');

      expect(output, code(r"""
final ConfigReader<Shape> $ShapeReader = ConfigReader.taggedBy('kind', {
  'circle': _$CircleReader,
  'square': $SquareReader,
});
"""));
      expect(output, isNot(contains(r' $CircleReader')));
      expect(output, code(r'Square.of($side)'));
    });

    test("variants use the readers in scope: declared readers, enums and other unions", () async {
      final output = await generated('''
@ConfigReadable()
sealed class Theme {}

final class Custom(final String color) implements Theme;

@ConfigReadable()
final ConfigReader<Custom> customReader = ConfigReader.string.map(Custom.new);

enum Preset implements Theme { dark, light }

@ConfigReadable(discriminatorKey: 'type')
sealed class Gradient implements Theme {}

final class Linear(final String from, final String to) extends Gradient;
''');

      expect(output, code(r"""
final ConfigReader<Theme> $ThemeReader = ConfigReader.tagged({
  'Custom': customReader,
  'Gradient': $GradientReader,
  'Preset': ConfigReader.byName<Preset>(Preset.values),
});
"""));
      expect(output, code(r"""
final ConfigReader<Gradient> $GradientReader = ConfigReader.taggedBy('type', {
  'Linear': _$LinearReader,
});
"""));
    });

    test('a union is the default reader for its type', () async {
      final output = await generated('''
@ConfigReadable()
sealed class Shape {}

final class Circle(final double radius) extends Shape;

@ConfigReadable()
class Canvas(final List<Shape> shapes, [ final Shape? focus ]);
''');

      expect(output, code(r"cursor.at('shapes').read(ConfigReader.listOf($ShapeReader))"));
      expect(output, code(r"cursor.at('focus').read($ShapeReader.optional)"));
    });

    test('a variant of two unions has one derived reader', () async {
      final output = await generated('''
@ConfigReadable()
sealed class Shape {}

@ConfigReadable()
sealed class Drawable {}

final class Circle(final double radius) implements Shape, Drawable;
''');

      expect(RegExp(r'_\$CircleReader=').allMatches(output), hasLength(1));
      expect(output, code(r"'Circle': _$CircleReader"));
    });
  });

  group('union errors', () {
    test('discriminatorKey only applies to unions, and @ConfigName only tags their variants', () async {
      final error = await errorOf('union_options_only_apply_to_unions_and_their_variants');

      expect(error, contains('4 @ConfigReadable problems'));
      expect(error, contains(
        'package:a/input.dart:4:7: @ConfigReadable(discriminatorKey:) only applies to a sealed class, which is read as a union',
      ));
      expect(error, contains('package:a/input.dart:7:7: @ConfigReadable(discriminatorKey:) only applies to a sealed class'));
      expect(error, contains(
        'package:a/input.dart:10:7: @ConfigName must annotate a parameter of a @ConfigReadable constructor or function',
      ));
      expect(error, contains('package:a/input.dart:16:19: @ConfigName must annotate a parameter'));
    });

    test('variants must be readable and tagged uniquely', () async {
      final error = await errorOf('variants_must_be_readable_and_tagged_uniquely');

      expect(error, contains('@ConfigReadable sealed class Empty has no subtypes to read'));
      expect(error, contains("variants of Odd can't be read: Boxed (generic), Mixed (a mixin)"));
      expect(error, contains("variants of Twice have more than one @ConfigName: Both ('a', 'b')"));
      expect(error, contains("variants of Shared share a tag: 'same' (First, Second); give one a @ConfigName"));
    });

    test('variants need a reader', () async {
      final error = await errorOf('variants_need_a_reader');

      expect(error, contains('Shape: 2 variants have no reader'));
      expect(error, contains('Inner: a sealed variant is a union of its own; annotate it with @ConfigReadable'));
      expect(error, contains(
        'Outline: needs a primary, unnamed, or a single constructor (factories only, since Outline is abstract)',
      ));
    });

    test("a derived variant's parameters need readers", () async {
      final error = await errorOf('a_derived_variants_parameters_need_readers');

      expect(error, contains('Circle: 1 parameter has no reader'));
      expect(error, contains('center (Point): annotate the type or a ConfigReader<Point> with @ConfigReadable'));
    });

    test('variants of a union tagged by a field must leave the tag alone', () async {
      final error = await errorOf('variants_of_a_union_tagged_by_a_field_must_leave_the_tag_alone');

      expect(error, contains("Shape: 4 variants can't be read beside the tag 'type'"));
      expect(error, contains('Preset: an enum is read from a name, not from a map'));
      expect(error, contains("Circle: parameter kind reads 'type' too; give it another key"));
      expect(error, contains('Keyed: it is tagged by key, so its map can hold only its tag'));
      expect(error, contains("Fielded: its own variants are tagged by 'type' too"));
    });
  });
}
