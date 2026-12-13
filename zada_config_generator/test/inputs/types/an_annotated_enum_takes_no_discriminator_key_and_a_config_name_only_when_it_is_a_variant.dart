import 'package:zada_config/zada_config.dart';

@ConfigReadable(discriminatorKey: 'type')
enum Mode { a }

@ConfigReadable()
@ConfigName('other')
enum Other { b }
