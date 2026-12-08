import 'package:zada_config/zada_config.dart';

sealed class Shape {
  @ConfigReadable()
  factory Shape(int sides) => _Polygon(sides);
}

final class _Polygon implements Shape {
  _Polygon(this.sides);

  final int sides;
}
