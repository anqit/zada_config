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
      expect(KeyMapper.snake('v2Api'), 'v2_api');
      expect(KeyMapper.snake('A2b'), 'a2b');
      expect(KeyMapper.snake('ABc'), 'a_bc');
    });

    test('keeps digits with the word before them, after lowercase letters or capitals alike', () {
      expect(KeyMapper.snake('http2Server'), 'http2_server');
      expect(KeyMapper.snake('HTTP2Server'), 'http2_server');
      expect(KeyMapper.snake('OAuth2Token'), 'o_auth2_token');
      expect(KeyMapper.snake('ipv6'), 'ipv6');
      expect(KeyMapper.snake('IPV6'), 'ipv6');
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

    test('builtIns holds each built-in that is not a chain, by the name of its constant', () {
      expect(KeyMapper.builtIns, {
        'camel': KeyMapper.camel,
        'pascal': KeyMapper.pascal,
        'snake': KeyMapper.snake,
        'kebab': KeyMapper.kebab,
        'upper': KeyMapper.upper,
        'lower': KeyMapper.lower,
      });
    });
  });

  group(r'$repeatedKeys', () {
    test('describes each shared key with the labels that share it, and nothing when keys are distinct', () {
      expect($repeatedKeys([ ('one', 'a'), ('two', 'b'), ('three', 'a') ]), [ "'a' (one, three)" ]);
      expect($repeatedKeys([ ('one', 'a'), ('two', 'b') ]), isEmpty);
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
