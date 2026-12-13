import 'package:zada_config/zada_config.dart' as z;

enum Mode { fast, safe }

@z.ConfigReadable()
class Server(
  final String host, [
  final List<Mode> modes = const [],
  @z.ConfigName('PORT') @z.ConfigField(useDefault: z.ConfigFallbackBehavior.whenNull) final int port = 80,
]);

@z.ConfigReadable()
class Idle();
