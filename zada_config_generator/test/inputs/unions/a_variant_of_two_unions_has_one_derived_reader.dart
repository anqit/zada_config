import 'package:zada_config/zada_config.dart';

@ConfigReadable()
sealed class Shape {}

@ConfigReadable()
sealed class Drawable {}

final class Circle(final double radius) implements Shape, Drawable;
