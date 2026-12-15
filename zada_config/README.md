# zada_config

zada_config is a Dart library for loading configuration into your own classes. It reads JSON files, maps and
environment variables, and can generate the code that reads your classes for you.

## Why

Reading config by hand usually means decoding some JSON and pulling values out of maps with casts. It's tedious to
write, and it fails one value at a time: you fix one mistake, run again, and find the next.

With zada_config you describe **what** your config looks like, and it works out **how** to read it. If anything's
wrong, you hear about all of it at once, with the path to each bad value.

## Quick start

Add the library, plus the generator and `build_runner`:

```yaml
dependencies:
  zada_config: ^0.1.0

dev_dependencies:
  build_runner: ^2.17.1
  zada_config_generator: ^0.1.0
```

Define the classes that hold your config, and mark them with `@ConfigReadable()`:

```dart
import 'package:zada_config/zada_config.dart';

part 'service_config.g.dart';

@ConfigReadable()
class ServiceConfig {
  final String host;
  final int port;
  final bool useHttps;
  final LogLevel logLevel;

  ServiceConfig(this.host, this.port, { this.useHttps = true, this.logLevel = LogLevel.info });
}

@ConfigReadable()
enum LogLevel { debug, info, warn, error }
```

Run `dart run build_runner build`. This generates a reader for each class, named after it: `$ServiceConfigReader` and
`$LogLevelReader`.

Write a config file:

```json
{
  "host": "example.com",
  "port": 8080,
  "logLevel": "debug"
}
```

And load it:

```dart
final config = await ConfigSource.fromJsonFile('config.json').readOrThrow($ServiceConfigReader);

print(config.host); // example.com
print(config.useHttps); // true
```

If the file has problems, the exception lists all of them:

```
ConfigException: failed to read config (3 failures)
  - .host: no key "host" at . [json file (config.json) at .]
  - .port: expected int, found string [json file (config.json) at .port]
  - .logLevel: unknown value "loud", expected one of debug, info, warn, error [json file (config.json) at .logLevel]
```

If you'd rather not deal with exceptions, use `read` instead of `readOrThrow`. It gives you a `ConfigResult`, which is
either a `Success` holding your config or a `Failure` holding the list of problems, and you can `switch` on it.

## Combining sources

Sources can be layered, with later ones overriding earlier ones:

```dart
final source = ConfigSource.fromJsonFile('config/defaults.json').withOverrides([
  ConfigSource.fromJsonFile('config/local.json').optional,
  ConfigSource.fromEnvironment(Platform.environment, { 'port': 'PORT' }),
]);
```

Nested objects are merged, so an override only needs the values it changes. `optional` skips a file that doesn't
exist, and environment variables that aren't set are skipped too.

Sources can also be given a fallback with `orElse`, or narrowed to one part with `at`. `ConfigSource.fromJson` and
`ConfigSource.fromMap` read config you already have in memory. To read from anywhere else, extend
`JsonTextConfigSource` or `RawConfigSource`.

Browsers can't read files, so on the web `fromJsonFile` fails with a `LoadFailure`. Everything else works there too. In
a Flutter app, you can load config bundled as an asset with `rootBundle.loadString` and pass it to
`ConfigSource.fromJson`.

## Customizing generated readers

The generated readers follow your constructors: parameters with defaults are optional in config, and nullable ones can
be left out.

- `@ConfigReadable(rename: KeyMapper.snake)` changes how names appear in config, here `useHttps` to `use_https`.
- `@ConfigName` sets the name of a single parameter or enum value.
- `@ConfigField` changes how a single parameter is read.
- A sealed class marked `@ConfigReadable()` is read as one of its subclasses.

For a type you can't annotate, like `Duration`, write a reader for it and mark that with `@ConfigReadable()`. The
generator will use it wherever that type comes up:

```dart
@ConfigReadable()
final ConfigReader<Duration> duration = ConfigReader.integer.map((ms) => Duration(milliseconds: ms));
```

## Writing readers by hand

You don't need the generator. Generated readers are made of the same pieces you can use yourself, and they're worth
knowing for the cases the generator doesn't cover.

A *reader* describes how to read one type. `ConfigReader.string` reads a string, `ConfigReader.listOf(...)` reads a
list, and so on. A reader doesn't do anything until you use it, so you can define readers once and reuse them anywhere.

A *cursor* is a position in your config. Inside a reader, you move the cursor with `at` and read what's there with
`read`:

```dart
final serverReader = ConfigReader((cursor) => (
  cursor.at('host').read(ConfigReader.string),
  cursor.at('port').read(ConfigReader.integer.withDefault(8080)),
).mapN(Server.new));
```

Each `read` gives its own result, and `mapN` combines them. If every field was read, it builds the `Server`. If any
failed, the reader fails with all of their problems.

There are built-in readers for the basic types, collections and enums, and ways to build new readers from them, add
defaults, and validate values. They're all covered in [Readers and cursors](doc/readers.md). There's also a complete
example in [example/main.dart](example/main.dart).

## Status

zada_config is at 0.1, and its API may change before 1.0.
