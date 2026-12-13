import 'package:zada_config/zada_config.dart';

@ConfigReadable()
sealed class Shape {}

final class Circle(final double radius) extends Shape;

final class Square(final double side) implements Shape;
