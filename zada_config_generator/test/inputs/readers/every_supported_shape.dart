import 'package:zada_config/zada_config.dart';

class A(final int v);
class B(final int v);
class C(final int v);
class D(final int v);

@ConfigReadable()
final ConfigReader<A> aReader = ConfigReader.integer.map(A.new);

@ConfigReadable()
ConfigReader<B> get bReader => ConfigReader.integer.map(B.new);

@ConfigReadable()
ConfigReader<C> cReader() => ConfigReader.integer.map(C.new);

class Readers {
  @ConfigReadable()
  static ConfigResult<D> readD(ConfigCursor cursor) => cursor.asInteger().map(D.new);
}

@ConfigReadable()
class Uses(final A a, final B b, final C c, final D d);
