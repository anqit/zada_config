import 'package:zada_config/zada_config.dart' as z;

part 'prefixed.g.dart';

enum Speed { slow, fast }

@z.ConfigSchema()
class Engine(
  final Speed speed, [
  final List<Speed> gears = const [],
  @z.ConfigKey('cylinders', useDefault: z.ConfigFallbackBehavior.whenNull) final int cylinders = 4,
]);

@z.ConfigSchema()
class Idle();

@z.ConfigSchema()
class Pause(final Idle? idle);
