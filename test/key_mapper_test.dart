import 'package:test/test.dart';
import 'package:zada_config/zada_config.dart';

String _trimmed(String name) => name.substring(1);

void main() {
  group('KeyMapper', () {
    test('splits at case changes, acronyms and separators', () {
      expect(KeyMapper.snake('serverClientId'), 'server_client_id');
      expect(KeyMapper.snake('httpURL'), 'http_url');
      expect(KeyMapper.snake('URLParser'), 'url_parser');
      expect(KeyMapper.snake('parseHTTPResponse'), 'parse_http_response');
      expect(KeyMapper.snake('http2Server'), 'http2_server');
      expect(KeyMapper.snake('kebab-case'), 'kebab_case');
      expect(KeyMapper.snake('ID'), 'id');
    });

    test('writes each case', () {
      expect(KeyMapper.camel('server_client_id'), 'serverClientId');
      expect(KeyMapper.pascal('serverClientId'), 'ServerClientId');
      expect(KeyMapper.kebab('ServerClientId'), 'server-client-id');
      expect(KeyMapper.screamingSnake('serverClientId'), 'SERVER_CLIENT_ID');
      expect(KeyMapper.upper('serverClientId'), 'SERVERCLIENTID');
      expect(KeyMapper.lower('ServerClientId'), 'serverclientid');
    });

    test('of wraps a function, and chain and then apply mappers in turn', () {
      expect(const KeyMapper.of(_trimmed)('xName'), 'Name');
      expect(const KeyMapper.chain([ KeyMapper.of(_trimmed), KeyMapper.kebab ])('xServerName'), 'server-name');
      expect(KeyMapper.pascal.then(KeyMapper.upper)('server_name'), 'SERVERNAME');
      expect(const KeyMapper.chain([])('serverName'), 'serverName');
    });
  });

  group(r'$distinctKeys', () {
    test('builds a map in entry order', () {
      expect(
        $distinctKeys([ ('B', 'b', 1), ('A', 'a', 2) ]).entries.map((e) => (e.key, e.value)),
        [ ('b', 1), ('a', 2) ],
      );
    });

    test('names every shared key and the entries that share it', () {
      expect(
        () => $distinctKeys([ ('one', 'a', 1), ('two', 'b', 2), ('three', 'a', 3), ('four', 'b', 4), ('five', 'c', 5) ]),
        throwsA(isA<ArgumentError>().having(
          (e) => e.message,
          'message',
          "keys must be distinct: 'a' (one, three), 'b' (two, four)",
        )),
      );
    });
  });
}
