import 'package:zada_config/zada_config.dart';

@ConfigReadable()
class Uses(final Set<String> tags, final Iterable<int> ports, final Map<String, Set<int?>> groups);
