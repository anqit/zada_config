import 'package:zada_config/zada_config.dart';

String upper(String name) => name.toUpperCase();

@ConfigReadable(rename: KeyMapper.of(upper))
enum Level { low, high }
