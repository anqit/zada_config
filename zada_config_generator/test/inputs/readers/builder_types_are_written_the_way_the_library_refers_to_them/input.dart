import 'package:zada_config/zada_config.dart';
import 'inner.dart' as i;

typedef Inners = Map<String, (i.Inner, { int? count })>;

@ConfigReadable()
i.Inner buildInner(int value) => i.Inner(value);

@ConfigReadable()
List<i.Inner>? maybeInners(int count) => null;

@ConfigReadable()
Inners buildInners(int count) => {};
