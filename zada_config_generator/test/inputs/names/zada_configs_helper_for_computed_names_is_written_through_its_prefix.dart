import 'package:zada_config/zada_config.dart' as z;

String upper(String name) => name.toUpperCase();

@z.ConfigReadable(rename: z.KeyMapper.of(upper))
enum Level { low }
