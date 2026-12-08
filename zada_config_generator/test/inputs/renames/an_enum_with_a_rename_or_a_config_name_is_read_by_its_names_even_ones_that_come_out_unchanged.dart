import 'package:zada_config/zada_config.dart';

@ConfigReadable(rename: KeyMapper.lower)
enum Level { low, high }

@ConfigReadable()
enum Mode { fast, @ConfigName('safe') safe }
