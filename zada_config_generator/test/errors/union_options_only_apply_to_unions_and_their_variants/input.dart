import 'package:zada_config/zada_config.dart';

@ConfigReadable(discriminatorKey: 'type')
class Plain(final int value);

@ConfigReadable(discriminatorKey: 'type')
Plain plain(int value) => Plain(value);

@ConfigName('other')
class Other(final int value);

sealed class Unannotated {}

final class Variant(final int value) extends Unannotated {
  @ConfigName('variant')
  factory Variant.of(int value) => Variant(value);
}
