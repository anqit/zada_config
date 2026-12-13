import 'package:zada_config/zada_config.dart';

class Point(final int x, final int y);

@ConfigReadable()
sealed class Shape {}

final class Circle(final Point center) extends Shape;
