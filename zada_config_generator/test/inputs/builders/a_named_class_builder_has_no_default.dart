import 'package:zada_config/zada_config.dart';

@ConfigReadable(name: 'inner')
class Inner(final int value);

@ConfigReadable()
class Uses(final Inner inner);
