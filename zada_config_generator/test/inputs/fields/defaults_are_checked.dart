import 'package:zada_config/zada_config.dart';

@ConfigReadable()
class Uses(
  @ConfigField(defaultValue: 'eighty') final int port,
  @ConfigField(required: true, useDefault: .whenNull) final int a,
  @ConfigField(useDefault: .never, defaultValue: 1) final int? b,
  @ConfigField(useDefault: .whenNull) final int c,
  @ConfigField(required: true, defaultValue: 1) final int d,
  @ConfigField(defaultValue: 2) final double ratio,
);
