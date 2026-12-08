import 'package:zada_config/zada_config.dart';

part 'renames.g.dart';

String upper(String name) => name.toUpperCase();

@ConfigSchema(rename: KeyMapper.kebab)
enum Theme { darkMode, @ConfigKey('hc') highContrast }

@ConfigSchema(rename: KeyMapper.of(upper))
enum Severity { low, high }

String initial(String name) => name.substring(0, 1);

@ConfigSchema(rename: KeyMapper.of(initial))
enum Phonetic { alpha, apple, bravo, beta, charlie }

@ConfigSchema(rename: KeyMapper.snake, discriminatorKey: 'kind')
sealed class Backend {}

final class LocalDisk(final String rootPath) extends Backend;

final class ObjectStore(final String bucketName) extends Backend;

@ConfigSchema(rename: KeyMapper.kebab)
class Site(final String siteName, final Theme theme, final Backend backend, @ConfigKey('LOG') final Severity logLevel);
