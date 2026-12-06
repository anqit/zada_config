import 'package:zada_config/zada_config.dart';

part 'unions.g.dart';

@ConfigSchema()
sealed class Shape {}

final class Circle(final double radius) extends Shape;

@ConfigSchema(discriminator: 'square')
final class Square(final double side) extends Shape;

final class Polygon(final int sides) implements Shape {
  @ConfigSchema(discriminator: 'regular')
  factory Polygon.regular(int sides) => Polygon(sides);
}

enum Point implements Shape { origin, unit }

@ConfigSchema(discriminatorKey: 'type')
sealed class Stroke implements Shape {}

final class Solid([ final double width = 1.0 ]) extends Stroke;

final class Dashed(final double width, final double gap) extends Stroke;

@ConfigSchema()
class Canvas(final List<Shape> shapes, [ final Stroke? border ]);
