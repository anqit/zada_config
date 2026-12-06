import 'package:zada_config/zada_config.dart';

@ConfigSchema(discriminatorKey: 'type')
class Plain(final int value);

@ConfigSchema(discriminatorKey: 'type')
Plain plain(int value) => Plain(value);

@ConfigSchema(discriminator: 'other')
class Other(final int value);

sealed class Unannotated {}

final class Variant(final int value) extends Unannotated {
  @ConfigSchema(discriminator: 'variant')
  factory Variant.of(int value) => Variant(value);
}
