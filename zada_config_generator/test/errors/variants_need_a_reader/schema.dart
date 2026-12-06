import 'package:zada_config/zada_config.dart';

@ConfigSchema()
sealed class Shape {}

sealed class Inner extends Shape {}

final class Dot(final int size) extends Inner;

abstract class Outline extends Shape {}
