part of 'config.dart';

sealed class const ConfigResult<A>() {
  ConfigResult<B> map<B>(B Function(A) f);
  ConfigResult<B> flatMap<B>(ConfigResult<B> Function(A) f);
  ConfigResult<(A, B)> zip<B>(ConfigResult<B> b);
  ConfigResult<A> mapFailures(ConfigFailure Function(ConfigFailure) f);

  A get getOrThrow;

  static ConfigResult<List<A>> sequence<A>(Iterable<ConfigResult<A>> results) {
    final List<ConfigFailure> errors = [];
    final List<A> values = [];
    for (final res in results) {
      switch (res) {
        case Success(:final result): values.add(result);
        case Failure(:final failures): errors.addAll(failures);
      }
    }

    return errors.isEmpty ? Success(values) : Failure(errors);
  }
}
final class const Success<A>(final A result) extends ConfigResult<A> {
  @override
  ConfigResult<B> map<B>(B Function(A) f) => Success(f(result));

  @override
  ConfigResult<B> flatMap<B>(ConfigResult<B> Function(A) f) => f(result);

  @override
  ConfigResult<(A, B)> zip<B>(ConfigResult<B> b) => flatMap((a) => b.map((b) => (a, b)));

  @override
  ConfigResult<A> mapFailures(ConfigFailure Function(ConfigFailure) f) => this;

  @override
  A get getOrThrow => result;

  @override
  String toString() => 'Success($result)';
}
final class const Failure<A>._(final IList<ConfigFailure> _failures) extends ConfigResult<A> {
  Failure(List<ConfigFailure> failures) : this._(IList(failures));

  factory of(ConfigFailure f) => Failure._(IListConst([f]));

  List<ConfigFailure> get failures => _failures.unlockView;

  @override
  ConfigResult<B> map<B>(B Function(A) f) => _cast();

  @override
  ConfigResult<B> flatMap<B>(ConfigResult<B> Function(A) f) => _cast();

  @override
  ConfigResult<(A, B)> zip<B>(ConfigResult<B> b) =>
      switch (b) {
        Failure(_failures: final bFailures) => Failure._(_failures.addAll(bFailures)),
        _ => this,
      }._cast();

  @override
  ConfigResult<A> mapFailures(ConfigFailure Function(ConfigFailure) f) =>
      Failure._(_failures.map(f).toIList());

  @override
  Never get getOrThrow => throw ConfigException(
      'failed to read config (${_failures.length} ${_failures.length == 1 ? 'failure' : 'failures'})', failures);

  @override
  String toString() => 'Failure(${failures.join('\n')})';

  Failure<B> _cast<B>() => Failure._(_failures);
}

extension ConfigResults2<A, B> on (ConfigResult<A>, ConfigResult<B>) {
  ConfigResult<R> mapN<R>(R Function(A, B) f) => $1.zip($2).map((z) => f(z.$1, z.$2));
}
extension ConfigResults3<A, B, C> on (ConfigResult<A>, ConfigResult<B>, ConfigResult<C>) {
  ConfigResult<R> mapN<R>(R Function(A, B, C) f) =>
      $1.zip($2).zip($3).map((z) => switch (z) {
        ((final a, final b), final c) => f(a, b, c),
      });
}
extension ConfigResults4<A, B, C, D> on (ConfigResult<A>, ConfigResult<B>, ConfigResult<C>, ConfigResult<D>) {
  ConfigResult<R> mapN<R>(R Function(A, B, C, D) f) =>
      $1.zip($2).zip($3).zip($4).map((z) => switch (z) {
        (((final a, final b), final c), final d) => f(a, b, c, d),
      });
}
extension ConfigResults5<A, B, C, D, E> on (ConfigResult<A>, ConfigResult<B>, ConfigResult<C>, ConfigResult<D>, ConfigResult<E>) {
  ConfigResult<R> mapN<R>(R Function(A, B, C, D, E) f) =>
      $1.zip($2).zip($3).zip($4).zip($5).map((z) => switch (z) {
        ((((final a, final b), final c), final d), final e) => f(a, b, c, d, e),
      });
}
