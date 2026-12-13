import 'package:zada_config/zada_config.dart';
import 'inner.dart' as i;

@ConfigReadable()
class Uses(@ConfigField(reader: 'compact') final i.Inner inner);
