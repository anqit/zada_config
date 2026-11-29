import 'package:zada_config/zada_config.dart';

@ConfigSchema()
class Uses(
  @ConfigKey(null, defaultValue: 'eighty') final int port,
  @ConfigKey(null, required: true, useDefault: .whenNull) final int a,
  @ConfigKey(null, useDefault: .never, defaultValue: 1) final int? b,
  @ConfigKey(null, useDefault: .whenNull) final int c,
  @ConfigKey(null, required: true, defaultValue: 1) final int d,
  @ConfigKey(null, defaultValue: 2) final double ratio,
);
