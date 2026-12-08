import 'package:zada_config/zada_config.dart';

enum Mode {
  a(1);

  final int level;

  @ConfigReadable()
  const Mode(this.level);
}

extension type Port(int value) {
  @ConfigReadable()
  Port.parse(String value) : this(int.parse(value));
}
