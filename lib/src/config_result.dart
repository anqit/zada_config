part of 'config.dart';

sealed class const ConfigResult<A>() {
  ConfigResult<B> map<B>(B Function(A) f);
  ConfigResult<B> flatMap<B>(ConfigResult<B> Function(A) f);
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
  ConfigResult<B> map<B>(B Function(A) f) => Failure._(_failures);

  @override
  ConfigResult<B> flatMap<B>(ConfigResult<B> Function(A) f) => Failure._(_failures);

  @override
  ConfigResult<A> mapFailures(ConfigFailure Function(ConfigFailure) f) =>
      Failure._(_failures.map(f).toIList());

  @override
  Never get getOrThrow => throw ConfigException(
      'failed to read config (${_failures.length} ${_failures.length == 1 ? 'failure' : 'failures'})', failures);

  @override
  String toString() => 'Failure(${failures.join('\n')})';
}

extension ConfigResults2<A, B> on (ConfigResult<A>, ConfigResult<B>) {
  ConfigResult<R> mapN<R>(R Function(A, B) f) => switch (this) {
    (Success(result: final a), Success(result: final b)) => Success(f(a, b)),
    _ => _combineFailures([ $1, $2, ]),
  };
}
extension ConfigResults3<A, B, C> on (ConfigResult<A>, ConfigResult<B>, ConfigResult<C>) {
  ConfigResult<R> mapN<R>(R Function(A, B, C) f) => switch (this) {
    (Success(result: final a), Success(result: final b), Success(result: final c)) => Success(f(a, b, c)),
    _ => _combineFailures([ $1, $2, $3, ]),
  };
}
extension ConfigResults4<A, B, C, D> on (ConfigResult<A>, ConfigResult<B>, ConfigResult<C>, ConfigResult<D>) {
  ConfigResult<R> mapN<R>(R Function(A, B, C, D) f) => switch (this) {
    (Success(result: final a), Success(result: final b), Success(result: final c), Success(result: final d)) =>
        Success(f(a, b, c, d)),
    _ => _combineFailures([ $1, $2, $3, $4, ]),
  };
}
extension ConfigResults5<A, B, C, D, E> on (ConfigResult<A>, ConfigResult<B>, ConfigResult<C>, ConfigResult<D>, ConfigResult<E>) {
  ConfigResult<R> mapN<R>(R Function(A, B, C, D, E) f) => switch (this) {
    (Success(result: final a), Success(result: final b), Success(result: final c), Success(result: final d), Success(result: final e)) =>
        Success(f(a, b, c, d, e)),
    _ => _combineFailures([ $1, $2, $3, $4, $5, ]),
  };
}
Failure<A> _combineFailures<A>(List<ConfigResult<Object?>> results) =>
    Failure(_failuresOf(results));
List<ConfigFailure> _failuresOf(List<ConfigResult<Object?>> results) => [
  for (final Failure(:failures) in results.whereType<Failure<Object?>>()) ...failures,
];
