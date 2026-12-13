import 'package:zada_config/zada_config.dart';

@ConfigReadable()
sealed class Shape {}

final class Circle(final double radius) extends Shape;

@ConfigReadable()
class Canvas(final List<Shape> shapes, [ final Shape? focus ]);
