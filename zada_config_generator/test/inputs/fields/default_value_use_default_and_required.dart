import 'package:zada_config/zada_config.dart';

class const Seconds(final int value);

@ConfigReadable()
final ConfigReader<Seconds> seconds = ConfigReader.integer.map(Seconds.new);

@ConfigReadable(name: 'port')
final ConfigReader<int?> portReader = ConfigReader.integer.map((p) => p == 0 ? null : p);

@ConfigReadable()
class Uses(
  @ConfigField(defaultValue: 80) final int port,
  @ConfigField(defaultValue: Seconds(5)) final Seconds timeout,
  @ConfigField(defaultValue: null) final String? name,
  [
    @ConfigField(defaultValue: 2.0) final double ratio = 1.5,
    @ConfigField(useDefault: .whenNull) final int retries = 3,
    @ConfigField(useDefault: .whenInvalid) final int? level,
    @ConfigField(required: true) final int? tag,
    @ConfigField(required: true) final int count = 1,
    @ConfigField(reader: 'port', useDefault: .whenNull) final int metrics = 9090,
    @ConfigField(useDefault: .never) final int? link,
    @ConfigField(required: true, useDefault: .never) final int limit = 5,
  ]
);
