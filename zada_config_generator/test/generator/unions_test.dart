import 'package:test/test.dart';

import 'helpers.dart';

void main() {
  final inputs = Inputs('unions');

  group('unions', () {
    inputs.output('a sealed class reads its variants tagged by key, deriving readers for unannotated ones', (output) {
      expect(output, code(r"final ConfigReader<Circle> _$CircleReader = ConfigReader.configMap"));
      expect(output, code(r"final ConfigReader<Square> _$SquareReader = ConfigReader.configMap"));
      expect(output, code(r"""
final ConfigReader<Shape> $ShapeReader = ConfigReader.tagged({
  'Circle': _$CircleReader,
  'Square': _$SquareReader,
});
"""));
    });

    inputs.output('discriminatorKey tags by a field, and @ConfigName replaces a tag without declaring a builder', (output) {
      expect(output, code(r"""
final ConfigReader<Shape> $ShapeReader = ConfigReader.taggedBy('kind', {
  'circle': _$CircleReader,
  'square': $SquareReader,
});
"""));
      expect(output, isNot(contains(r' $CircleReader')));
      expect(output, code(r'Square.of($side)'));
    });

    inputs.output("variants use the readers in scope: declared readers, enums and other unions", (output) {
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

    inputs.output('a union is the default reader for its type', (output) {
      expect(output, code(r"cursor.at('shapes').read(ConfigReader.listOf($ShapeReader))"));
      expect(output, code(r"cursor.at('focus').read($ShapeReader.optional)"));
    });

    inputs.output('a variant of two unions has one derived reader', (output) {
      expect(RegExp(r'_\$CircleReader=').allMatches(output), hasLength(1));
      expect(output, code(r"'Circle': _$CircleReader"));
    });
  });

  group('union errors', () {
    inputs.error('discriminatorKey only applies to unions, and @ConfigName only tags their variants', (error) {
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

    inputs.error('variants must be readable and tagged uniquely', (error) {
      expect(error, contains('@ConfigReadable sealed class Empty has no subtypes to read'));
      expect(error, contains("variants of Odd can't be read: Boxed (generic), Mixed (a mixin)"));
      expect(error, contains("variants of Twice have more than one @ConfigName: Both ('a', 'b')"));
      expect(error, contains("variants of Shared share a tag: 'same' (First, Second); give one a @ConfigName"));
    });

    inputs.error('variants need a reader', (error) {
      expect(error, contains('Shape: 2 variants have no reader'));
      expect(error, contains('Inner: a sealed variant is a union of its own; annotate it with @ConfigReadable'));
      expect(error, contains(
        'Outline: needs a primary, unnamed, or a single constructor (factories only, since Outline is abstract)',
      ));
    });

    inputs.error("a derived variant's parameters need readers", (error) {
      expect(error, contains('Circle: 1 parameter has no reader'));
      expect(error, contains('center (Point): annotate the type or a ConfigReader<Point> with @ConfigReadable'));
    });

    inputs.error('variants of a union tagged by a field must leave the tag alone', (error) {
      expect(error, contains("Shape: 4 variants can't be read beside the tag 'type'"));
      expect(error, contains('Preset: an enum is read from a name, not from a map'));
      expect(error, contains("Circle: parameter kind reads 'type' too; give it another key"));
      expect(error, contains('Keyed: it is tagged by key, so its map can hold only its tag'));
      expect(error, contains("Fielded: its own variants are tagged by 'type' too"));
    });
  });
}
