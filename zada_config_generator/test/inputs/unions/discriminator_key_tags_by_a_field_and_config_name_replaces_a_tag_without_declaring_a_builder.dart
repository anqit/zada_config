import 'package:zada_config/zada_config.dart';

@ConfigReadable(discriminatorKey: 'kind')
sealed class Shape {}

@ConfigName('circle')
final class Circle(final double radius) extends Shape;

final class Square(final double side) extends Shape {
  @ConfigReadable()
  @ConfigName('square')
  factory Square.of(double side) => Square(side * 2);
}
