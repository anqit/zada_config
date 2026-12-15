# Readers and cursors

A `ConfigReader<A>` describes how to read an `A`. A `ConfigCursor` is a position in the config. To read something, you
move a cursor to where it is and hand it a reader:

```dart
final ConfigResult<int> port = cursor.at('server.port').read(ConfigReader.integer);
```

Reading gives back a `ConfigResult`, which is either `Success` with the value or `Failure` with a list of everything
that went wrong.

## Cursors

You usually get a cursor from inside a reader you're writing:

```dart
final serverReader = ConfigReader((cursor) => (
  cursor.at('host').read(ConfigReader.string),
  cursor.at('port').read(ConfigReader.integer),
).mapN(Server.new));
```

| method | does |
|---|---|
| `at('a.b')` | moves to a dotted path below the cursor |
| `atIndex(0)` | moves to an item in a list |
| `read(reader)` | reads the value here |
| `maybeRead(reader)` | reads the value here, or gives `null` if it's missing or `null` |
| `fields()` | gives a cursor for each key of the map here |
| `items()` | gives a cursor for each item of the list here |
| `invalid('message')` | fails at this path, for values you've read but don't accept |
| `reject('message')` | fails if anything is here, for keys that were removed or renamed |

Moving never fails. If you move somewhere that doesn't exist, the read there fails, and the failure names the full
path you asked for.

There are also shortcuts for the basic types: `asString()`, `asInteger()`, `asDouble()`, `asNumber()`,
`asBoolean()`, `asUri()`, `asMap()` and `asList()`, and a `maybe` version of each (`maybeString()` and so on) that
gives `null` for a missing value.

A loaded `Config` has the same methods, so you can also read from one directly:

```dart
final config = (await source.config()).getOrThrow;
final port = config.at('server.port').asInteger();
```

## Built-in readers

All of these are static members of `ConfigReader`.

| reader | reads |
|---|---|
| `string` | a string |
| `integer` | an int |
| `doubleReader` | a number, as a double |
| `number` | an int or a double |
| `boolean` | a bool |
| `nullReader` | `null` |
| `uri` | a string, parsed as a `Uri` |
| `json` | a string containing JSON, decoded |
| `rawMap`, `rawList` | a map or list, as plain Dart objects |

They don't convert between types. `integer` fails on `"8080"`, and `string` fails on `8080`.

### Collections

| reader | reads |
|---|---|
| `listOf(reader)` | a list, reading each item with `reader` |
| `setOf(reader)` | a list with no repeated items, as a set |
| `mapOf(reader)` | a map, reading each value with `reader` |
| `mapItems(f)`, `mapFields(f)` | a list or map, reading each item or entry with a function, for when you need the index or key |

When several items fail, all of them are reported.

### Choices

| reader | reads |
|---|---|
| `byName(MyEnum.values)` | an enum value, by its name |
| `choice(keyReader, { ... })` | a key, looked up in a map of values |
| `tagged({ ... })` | a map with one key, which picks the reader for its value: `{ "circle": { "radius": 1 } }` |
| `taggedBy('type', { ... })` | a map with a field that picks the reader for the whole map: `{ "type": "circle", "radius": 1 }` |

```dart
final shape = ConfigReader.taggedBy('type', {
  'circle': circleReader,
  'square': squareReader,
});
```

## Building readers

New readers are usually made from existing ones.

`map` changes the value a reader gives:

```dart
final timeout = ConfigReader.integer.map((ms) => Duration(milliseconds: ms));
```

`mapResultWithCursor` lets you reject a value, at its own path:

```dart
final port = ConfigReader.integer.mapResultWithCursor((cursor, port) =>
    port > 0 && port < 65536 ? Success(port) : cursor.invalid('not a valid port'));
```

`mapResult` is the same without the cursor, and `flatMap` picks another reader based on what the first one read.

For anything else, write the reader from scratch with `ConfigReader((cursor) => ...)`, returning a `ConfigResult`. If
your code throws instead, wrap it in `ConfigReader.attempt`, and an exception becomes a failure:

```dart
final pattern = ConfigReader.attempt((cursor) => RegExp(cursor.asString().getOrThrow));
```

### Reading several values

Each read gives its own result. To combine them, put them in a record and call `mapN`. If they all succeeded, your
function is called with the values; if not, you get every failure from all of them:

```dart
final serverReader = ConfigReader((cursor) => (
  cursor.at('host').read(ConfigReader.string),
  cursor.at('port').read(ConfigReader.integer),
  cursor.at('secure').read(ConfigReader.boolean.withDefault(true)),
).mapN(Server.new));
```

`mapN` works for up to five results. For more, use `zip`, which pairs two results into one. Each `zip` nests the
pair one level deeper, so the values come out as nested records that you can take apart with a pattern:

```dart
final databaseReader = ConfigReader((cursor) {
  final host = cursor.at('host').read(ConfigReader.string);
  final port = cursor.at('port').read(ConfigReader.integer);
  final name = cursor.at('name').read(ConfigReader.string);
  final user = cursor.at('user').read(ConfigReader.string);
  final password = cursor.at('password').read(ConfigReader.string);
  final poolSize = cursor.at('poolSize').read(ConfigReader.integer.withDefault(10));

  return host.zip(port).zip(name).zip(user).zip(password).zip(poolSize).map((values) => switch (values) {
    (((((final host, final port), final name), final user), final password), final poolSize) =>
        Database(host, port, name, user, password, poolSize),
  });
});
```

Like `mapN`, `zip` keeps the failures from both sides, so every bad field is still reported. This is also what
generated readers look like, if you'd rather not write it yourself.

## Missing values and nulls

A plain reader fails if there's nothing at its path or the value is `null`. These change that:

| | missing | `null` | wrong type |
|---|---|---|---|
| `reader` | fails | fails | fails |
| `reader.nullable` | fails | `null` | fails |
| `reader.optional` | `null` | `null` | fails |
| `reader.withDefault(x)` | `x` | fails | fails |
| `reader.ifNull(x)` | `x` | `x` | fails |
| `reader.orElse(x)` | `x` | `x` | `x` |

`orElse` also swallows values of the wrong type, so a mistake in config quietly turns into the default. Use it only
where that's what you want.

`withDefault` and `withNullableDefault` also take a `fallbackWhen:` argument, if you need a combination the table
doesn't cover.
