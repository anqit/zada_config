import 'package:zada_config/zada_config.dart';

part 'presence.g.dart';

@ConfigReadable()
class Presence(final int a, final int? b, [ final int? c, final int? d = 1, final int e = 2, ]);

@ConfigReadable()
class NamedPresence({ required final int a, required final int? b, final int? c, final int? d = 1, final int e = 2, });

@ConfigReadable()
class Mixed(final int a, final int? b, { required final int c, final int? d, final int e = 2, });

@ConfigReadable(name: 'built')
Mixed buildMixed(int a, int? b, { required int c, int? d, int e = 2 }) => Mixed(a, b, c: c, d: d, e: e);

@ConfigReadable()
class const Inner([ final int x = 1, ]);

@ConfigReadable(name: 'maybe')
Inner? maybeInner([ int? x ]) => x == null ? null : Inner(x);

@ConfigReadable()
class Nested(final Inner a, final Inner? b, [ final Inner? c, final Inner? d = const Inner(2), final Inner e = const Inner(3), ]);

@ConfigReadable()
class Holder([ @ConfigField(reader: 'maybe') final Inner? inner, ]);

@ConfigReadable()
class Defaults(
  @ConfigField(defaultValue: 80) final int port,
  [
    @ConfigField(defaultValue: 2.0) final double ratio = 1.5,
    @ConfigField(useDefault: .whenNull) final int retries = 3,
    @ConfigField(useDefault: .whenInvalid) final int? level,
    @ConfigField(required: true) final int? tag,
    @ConfigField(required: true) final int count = 1,
  ]
);
