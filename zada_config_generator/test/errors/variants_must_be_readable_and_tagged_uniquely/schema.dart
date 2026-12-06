import 'package:zada_config/zada_config.dart';

@ConfigSchema()
sealed class Empty {}

@ConfigSchema()
sealed class Odd {}

final class Boxed<T>(final T value) extends Odd;

mixin Mixed on Odd {}

@ConfigSchema()
sealed class Twice {}

@ConfigSchema(discriminator: 'a')
final class Both(final int value) extends Twice {
  @ConfigSchema(name: 'other', discriminator: 'b')
  factory Both.other(int value) => Both(value);
}

@ConfigSchema()
sealed class Shared {}

@ConfigSchema(discriminator: 'same')
final class First(final int value) extends Shared;

@ConfigSchema(discriminator: 'same')
final class Second(final int value) extends Shared;
