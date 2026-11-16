import 'package:test/test.dart';
import 'package:zada_config/zada_config.dart';

import 'fixtures/endpoint.dart';
import 'fixtures/server.dart';
import 'fixtures/service.dart';

Future<A> _read<A>(ConfigReader<A> reader, Map<String, dynamic> config) => ConfigSource.fromMap(config).readOrThrow(reader);

Future<List<ConfigFailure>> _failures<A>(ConfigReader<A> reader, Map<String, dynamic> config) async =>
    switch (await ConfigSource.fromMap(config).read(reader)) {
      Failure(:final failures) => failures,
      final Success<A> success => fail('expected failures, got $success'),
    };

void main() {
  group('fields', () {
    test('built-in types, nullables and defaults', () async {
      final server = await _read($ServerReader, { 'host': 'example.com' });

      expect(server.host, 'example.com');
      expect(server.port, isNull);
      expect(server.timeout, 2.5);

      final tuned = await _read($ServerReader, { 'host': 'example.com', 'port': 8080, 'timeout': 5 });

      expect(tuned.port, 8080);
      expect(tuned.timeout, 5.0);
    });

    test('named parameters and config keys', () async {
      final flags = await _read($FlagsReader, { 'is-on': true, 'link': 'https://example.com/docs' });

      expect(flags.on, isTrue);
      expect(flags.link, Uri.parse('https://example.com/docs'));
    });

    test('failures from every field are collected', () async {
      final failures = await _failures($ServerReader, { 'port': 'not a number', 'timeout': false });

      expect(failures, hasLength(3));
      expect(failures.whereType<MissingFieldFailure>(), hasLength(1));
      expect(failures.whereType<WrongTypeFailure>(), hasLength(2));
    });
  });

  group('named schemas', () {
    test('a class has its default and named readers', () async {
      final endpoint = await _read($EndpointReader, { 'host': 'api.example.com', 'port': 443 });
      final parsed = await _read($EndpointReader$url, { 'url': 'https://auth.example.com:8443' });

      expect((endpoint.host, endpoint.port), ('api.example.com', 443));
      expect((parsed.host, parsed.port), ('auth.example.com', 8443));
    });
  });

  group('composition', () {
    final config = {
      'server': { 'host': 'example.com' },
      'flags': { 'is-on': false },
      'api': { 'host': 'api.example.com', 'port': 443 },
      'auth': { 'url': 'https://auth.example.com:8443' },
      'timeout': 30,
      'retry-delay': 2,
      'jitter': 250,
      'metricsPort': 0,
    };

    test('nested schemas, named readers and every reader shape', () async {
      final service = await _read($ServiceReader, config);

      expect(service.server.host, 'example.com');
      expect(service.flags.on, isFalse);
      expect(service.api.host, 'api.example.com');
      expect(service.auth?.port, 8443);
      expect(service.timeout.value, 30);
      expect(service.retryDelay.value, 120);
      expect(service.jitter?.value, 250);
      expect(service.metricsPort, isNull);
    });

    test('optional fields may be absent', () async {
      final service = await _read($ServiceReader, { ...config }..remove('auth')..remove('jitter')..remove('metricsPort'));

      expect(service.auth, isNull);
      expect(service.jitter, isNull);
      expect(service.metricsPort, isNull);
    });

    test('failures in nested readers surface at their paths', () async {
      final failures = await _failures($ServiceReader, { ...config, 'api': { 'host': 'api.example.com' }, 'timeout': 'soon' });

      expect(failures, hasLength(2));
      expect(failures.map((f) => f.toString()).join('\n'), allOf(contains('api.port'), contains('timeout')));
    });
  });
}
