import 'package:zada_config/zada_config.dart';

String upper(String name) => name.toUpperCase();

@ConfigReadable(rename: KeyMapper.of(upper), discriminatorKey: 'type')
sealed class Shape {}

final class Circle(final double radius) extends Shape;
