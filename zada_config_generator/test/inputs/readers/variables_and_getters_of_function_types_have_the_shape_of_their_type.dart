import 'package:zada_config/zada_config.dart';

class A(final int v);
class B(final int v);
class C(final int v);
class D(final int v);
class E(final int v);

typedef CursorRead<T> = ConfigResult<T> Function(ConfigCursor cursor);

@ConfigReadable()
final ConfigReader<A> Function() aReader = () => ConfigReader.integer.map(A.new);

@ConfigReadable()
ConfigReader<B> Function() get bReader => () => ConfigReader.integer.map(B.new);

@ConfigReadable()
final ConfigResult<C> Function(ConfigCursor) readC = (cursor) => cursor.asInteger().map(C.new);

@ConfigReadable()
ConfigResult<D> Function(ConfigCursor) get readD => (cursor) => cursor.asInteger().map(D.new);

class Readers {
  @ConfigReadable()
  static final CursorRead<E> readE = (cursor) => cursor.asInteger().map(E.new);
}

@ConfigReadable()
class Uses(final A a, final B b, final C c, final D d, final E e);
