import 'package:zada_config/zada_config.dart';

@ConfigSchema(name: 'inner')
class Inner(final int value);

@ConfigSchema()
class Uses(final Inner inner);
