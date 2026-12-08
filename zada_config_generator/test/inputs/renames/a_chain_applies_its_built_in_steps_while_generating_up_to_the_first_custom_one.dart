import 'package:zada_config/zada_config.dart';

String trimmed(String name) => name.substring(1);

@ConfigReadable(rename: KeyMapper.screamingSnake)
class Loud(final String hostName);

@ConfigReadable(rename: KeyMapper.chain([ KeyMapper.pascal, KeyMapper.upper ]))
class Joined(final String hostName);

@ConfigReadable(rename: KeyMapper.chain([ KeyMapper.snake, KeyMapper.of(trimmed) ]))
class Trimmed(final String hostName);

@ConfigReadable(rename: KeyMapper.chain([ KeyMapper.of(trimmed), KeyMapper.chain([ KeyMapper.kebab, KeyMapper.upper ]) ]))
class Mixed(final String xHostName);
