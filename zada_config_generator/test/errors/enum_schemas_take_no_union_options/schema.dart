import 'package:zada_config/zada_config.dart';

@ConfigSchema(discriminatorKey: 'type')
enum Mode { a }

@ConfigSchema(discriminator: 'other')
enum Other { b }
