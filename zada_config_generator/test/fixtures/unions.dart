import 'package:zada_config/zada_config.dart';

part 'unions.g.dart';

@ConfigReadable()
sealed class Shape {}

final class Circle(final double radius) extends Shape;

@ConfigName('square')
final class Square(final double side) extends Shape;

final class Polygon(final int sides) implements Shape {
  @ConfigReadable()
  @ConfigName('regular')
  factory Polygon.regular(int sides) => Polygon(sides);
}

enum Point implements Shape { origin, unit }

@ConfigReadable(discriminatorKey: 'type')
sealed class Stroke implements Shape {}

final class Solid([ final double width = 1.0 ]) extends Stroke;

final class Dashed(final double width, final double gap) extends Stroke;

@ConfigReadable()
class Canvas(final List<Shape> shapes, [ final Stroke? border ]);
