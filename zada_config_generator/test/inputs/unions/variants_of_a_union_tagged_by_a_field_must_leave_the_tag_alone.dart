import 'package:zada_config/zada_config.dart';

@ConfigReadable(discriminatorKey: 'type')
sealed class Shape {}

@ConfigReadable()
@ConfigName('preset')
enum Preset implements Shape { dot }

final class Circle(@ConfigName('type') final String kind) extends Shape;

@ConfigReadable()
sealed class Keyed implements Shape {}

final class KeyedA(final int a) extends Keyed;

@ConfigReadable(discriminatorKey: 'type')
sealed class Fielded implements Shape {}

final class FieldedA(final int a) extends Fielded;
