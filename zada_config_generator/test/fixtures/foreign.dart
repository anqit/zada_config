import 'package:zada_config/zada_config.dart';

import 'durations.dart' as d;

part 'foreign.g.dart';

typedef Backoff = List<d.Seconds>;

@ConfigSchema(name: 'hours')
d.Seconds hours(int hours) => d.Seconds(hours * 3600);

@ConfigSchema()
Backoff backoff(int base, int steps) => [ for (var i = 0; i < steps; i++) d.Seconds(base << i) ];
