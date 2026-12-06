import 'package:zada_config/zada_config.dart';

@ConfigSchema(discriminatorKey: 'type')
sealed class Shape {}

@ConfigSchema(discriminator: 'preset')
enum Preset implements Shape { dot }

final class Circle(@ConfigKey('type') final String kind) extends Shape;

@ConfigSchema()
sealed class Keyed implements Shape {}

final class KeyedA(final int a) extends Keyed;

@ConfigSchema(discriminatorKey: 'type')
sealed class Fielded implements Shape {}

final class FieldedA(final int a) extends Fielded;
