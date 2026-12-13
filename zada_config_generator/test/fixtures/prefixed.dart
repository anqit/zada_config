import 'package:zada_config/zada_config.dart' as z;

part 'prefixed.g.dart';

enum Speed { slow, fast }

@z.ConfigReadable()
class Engine(
  final Speed speed, [
  final List<Speed> gears = const [],
  @z.ConfigName('cylinders') @z.ConfigField(useDefault: z.ConfigFallbackBehavior.whenNull) final int cylinders = 4,
]);

@z.ConfigReadable()
class Idle();

@z.ConfigReadable()
class Pause(final Idle? idle);
