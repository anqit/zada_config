import 'package:zada_config/zada_config.dart';

@ConfigReadable(rename: KeyMapper.snake)
sealed class Shape {}

final class BigCircle(final double outerRadius) extends Shape;

@ConfigName('Square')
final class Square(final double side) extends Shape;
