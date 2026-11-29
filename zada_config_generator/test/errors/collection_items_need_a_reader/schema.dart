import 'package:zada_config/zada_config.dart';

class Unknown(final int a);

@ConfigSchema()
class Uses(final List<Unknown> list, final Map<String, List<Unknown>> nested, final Map<int, String> keyed);
