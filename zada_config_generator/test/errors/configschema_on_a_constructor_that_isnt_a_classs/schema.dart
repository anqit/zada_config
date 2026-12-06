import 'package:zada_config/zada_config.dart';

enum Mode {
  a(1);

  final int level;

  @ConfigSchema()
  const Mode(this.level);
}

extension type Port(int value) {
  @ConfigSchema()
  Port.parse(String value) : this(int.parse(value));
}
