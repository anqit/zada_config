import 'package:zada_config/zada_config.dart';

part 'choices.g.dart';

enum Level { low, high }

@ConfigSchema()
enum Channel { email, sms }

@ConfigSchema()
class Alert(final Level level, [ final List<Level> escalation = const [], final Channel? channel, ]);
