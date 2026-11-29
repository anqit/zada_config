import 'package:zada_config/zada_config.dart';

part 'presence.g.dart';

@ConfigSchema()
class Presence(final int a, final int? b, [ final int? c, final int? d = 1, final int e = 2, ]);

@ConfigSchema()
class NamedPresence({ required final int a, required final int? b, final int? c, final int? d = 1, final int e = 2, });

@ConfigSchema()
class Mixed(final int a, final int? b, { required final int c, final int? d, final int e = 2, });

@ConfigSchema(name: 'built')
Mixed buildMixed(int a, int? b, { required int c, int? d, int e = 2 }) => Mixed(a, b, c: c, d: d, e: e);

@ConfigSchema()
class const Inner([ final int x = 1, ]);

@ConfigSchema(name: 'maybe')
Inner? maybeInner([ int? x ]) => x == null ? null : Inner(x);

@ConfigSchema()
class Nested(final Inner a, final Inner? b, [ final Inner? c, final Inner? d = const Inner(2), final Inner e = const Inner(3), ]);

@ConfigSchema()
class Holder([ @ConfigKey.reader('maybe') final Inner? inner, ]);

@ConfigSchema()
class Defaults(
  @ConfigKey(null, defaultValue: 80) final int port,
  [
    @ConfigKey(null, defaultValue: 2.0) final double ratio = 1.5,
    @ConfigKey(null, useDefault: .whenNull) final int retries = 3,
    @ConfigKey(null, useDefault: .whenInvalid) final int? level,
    @ConfigKey(null, required: true) final int? tag,
    @ConfigKey(null, required: true) final int count = 1,
  ]
);
