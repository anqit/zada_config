import 'package:zada_config/zada_config.dart';

@ConfigReadable()
sealed class Empty {}

@ConfigReadable()
sealed class Odd {}

final class Boxed<T>(final T value) extends Odd;

mixin Mixed on Odd {}

@ConfigReadable()
sealed class Twice {}

@ConfigName('a')
final class Both(final int value) extends Twice {
  @ConfigReadable(name: 'other')
  @ConfigName('b')
  factory Both.other(int value) => Both(value);
}

@ConfigReadable()
sealed class Shared {}

@ConfigName('same')
final class First(final int value) extends Shared;

@ConfigName('same')
final class Second(final int value) extends Shared;
