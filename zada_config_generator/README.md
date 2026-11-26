# zada_config_generator

Generates `ConfigReader`s for `@ConfigSchema` builders: constructors, top-level functions and static methods.

## Layout

| file | job | main types |
|---|---|---|
| `library_readers.dart` | Find what one library declares: its readers and its schemas, plus any misused annotations. | `Reader`, `Schema`, `LibraryReaders` |
| `reader_scope.dart` | Work out which readers a library can see, and choose one for each parameter. | `ReaderScope`, `VisibleReader`, `Lookup` |
| `config_reader_generator.dart` | Write out the code for each schema. | `ConfigReaderGenerator`, `_Field` |

## Flow

`build.yaml` registers `configReaderBuilder` (`lib/builder.dart`), a `SharedPartBuilder` that runs `ConfigReaderGenerator`
on each library. `source_gen:combining_builder` then merges the output into the library's `.g.dart` part. For each library:

1. `LibraryReaders.of(library)` scans the library's annotated elements and sorts each `@ConfigSchema` into one of:
   - a hand-written **reader**: a variable, getter or function that gives a `ConfigReader`;
   - a **schema**: a builder to generate a reader from;
   - a **problem**.

   `throwProblems()` stops generation if anything was misused.
2. If there are no schemas, it outputs nothing.
3. `ReaderScope.of(library)` collects every reader visible from the library: built-ins, the library's own readers
   (generated ones included), and readers reached through imports and exports, respecting prefixes and `show`/`hide`.
4. `_generate(schema)` runs for each schema:
   - it looks up a reader for every builder parameter;
   - if any lookup fails, it reports all the failures together, with hints;
   - otherwise it emits one `final ConfigReader<T> $TReader = ConfigReader((cursor) { ... });`.

For example:

```dart
@ConfigSchema()
class Server(final String host, [ final int? port, final double timeout = 2.5, ]);
```

generates:

```dart
final ConfigReader<Server> $ServerReader = ConfigReader((cursor) {
  final $host = cursor.at('host').read(ConfigReader.string);
  final $port = cursor.at('port').read(ConfigReader.integer.optional);
  final $timeout = cursor.at('timeout').read(ConfigReader.doubleReader.withDefault(2.5));
  return $host.zip($port).zip($timeout).map((z) => switch (z) { ((final $host, final $port), final $timeout) => Server($host, $port, $timeout), });
}).notNull;
```

`.notNull` makes the reader reject an explicit `null`, so a required `Server` field given `null` fails rather than
building `Server` from its defaults. A builder returning `T?` ends in `.notNullNode` instead, which still rejects a
config `null` but keeps a `null` the builder returns.

## Models

### `Reader`

Any reader the generator can refer to, whether hand-written, built-in or generated. It's plain data:

- `type` is always non-null. Nullability is the separate `nullable` flag.
- `name` comes from `@ConfigSchema(name:)`. A `null` name means the reader is the unnamed default reader for its type.
- How to refer to it: a static owner, if it has one (`Defaults` in `Defaults.port`), and its identifier. The top-level
  name, which is the owner or else the identifier, is what imports and `show`/`hide` apply to.
- `shape` says how to turn the reference into a `ConfigReader`:

  | `shape` | the declaration | the expression |
  |---|---|---|
  | `value` | is a reader | the reference itself |
  | `call` | is a no-argument function returning one | the reference plus `()` |
  | `cursor` | is a `(ConfigCursor) → ConfigResult` | the reference wrapped in `ConfigReader(...)` |

- `expression(prefix)` builds the source text, with an import prefix if one is needed.
- `location` is used only in error messages.

### `Schema`

A builder to generate from: `builder`, the `type` it builds, `nullable` and `name`.

- `readerName` is `$TypeReader`, or `$TypeReader$name` for a named schema.
- `invocation` is how the generated code calls the builder:

  | builder | `invocation` |
  |---|---|
  | unnamed constructor | `Type` |
  | named constructor | `Type.name` |
  | static method | `Owner.method` |
  | top-level function | `function` |

- `reader` is the `Reader` that the generated reader will be. It's added to the library's readers, so schemas can use
  each other, both within a library and across imports.

### `LibraryReaders`

The result of scanning one library: `schemas`, `readers` and `problems`. It's cached per `LibraryElement`, so imported
libraries are scanned once.

### `VisibleReader`

A `Reader` plus the exact expression used to refer to it from the current library, for example `d.millisReader` through
a prefixed import.

### `Lookup`

The result of choosing a reader for one parameter:

- `Found` is the one reader to use.
- `Ambiguous` means several unnamed readers match.
- `UnknownName` means `@ConfigKey.reader('x')` names a reader that isn't in scope.
- `WrongType` means the named reader reads a different type.
- `Missing` means no unnamed reader matches.

## Key functions

### Scanning (`LibraryReaders`)

- `_annotatable` lists every element that could carry an annotation: types, their members, constructors, top-level
  declarations, and all of their parameters.
- `_declare` sorts one annotated element:
  - classes, constructors, and functions that aren't readers become schemas, through `_declareSchema`;
  - setters and instance members are rejected;
  - anything else matched by `_shapeOf` becomes a `Reader`, and no match is a problem.
- `_shapeOf` recognises the three reader shapes from the declared type.
- `_classConstructor` picks the constructor for a class-level annotation: primary first, then unnamed, then the only
  generative constructor.
- The final checks cover:
  - `@ConfigKey` placement;
  - reader names, which are unique per library regardless of type;
  - one unnamed reader per type and nullability;
  - unique generated reader names.

### Scope and lookup (`ReaderScope`)

- The constructor adds the built-ins and the library's own readers, then walks the imports.
  - `_search` follows exports recursively, adding the import's prefix and combining `show`/`hide` filters along the
    way. It skips private names and guards against export cycles.
  - It then repeats the name-uniqueness check over everything visible.
- `lookup(parameter)` works in one of two ways:
  - **With `@ConfigKey.reader('x')`**, it finds the reader by name, then checks it with `fits`.
  - **Without**, `_defaultsFor` gathers the unnamed readers that pass `accepts`. If a nullable candidate exists for a
    nullable parameter, it's preferred. Exactly one candidate gives `Found`; more than one gives `Ambiguous`. So an
    unnamed builder returning `T?` becomes the default for `T?` fields in scope. Give it a `name:` to use it only where
    `@ConfigKey.reader` asks for it.
- `accepts` and `fits` do the type matching:
  - `accepts` is used for default readers and requires the exact type.
  - `fits` is used for named readers and allows a subtype, since naming a reader is an explicit choice.
  - Both refuse a nullable reader for a parameter that can't take `null`.
- `globalReaders` is used only for error messages. It scans every non-SDK library plus the package's `lib/`, so an error
  can say "found X in Y, import it here".

### Code output (`ConfigReaderGenerator`)

- `_generate` does the lookups, the error reporting and the output for one schema.
- `_describe` turns a failed `Lookup` into a message with a hint:
  - for `UnknownName`, whether the name exists elsewhere and needs importing;
  - for `Missing`, which named readers could be picked, or that the type needs a `@ConfigSchema`.
- `_Field` generates one parameter:
  - `local` is the `$name` variable;
  - `readExpression` is `cursor.at(key).read(reader + combinator)`. The combinator follows Dart's parameter rules:

    | parameter | combinator |
    |---|---|
    | required `T` | none |
    | required `T?` | `.nullable` |
    | optional `T?` | `.optional` |
    | optional `T? = d` | `.withNullableDefault(d)` |
    | optional `T = d` | `.withDefault(d)` |

  - `argument` is `name: $name` for a named parameter, or a plain positional `$name`.
- `_combine`, `_zipped` and `_pattern` build the return line:
  - no fields: `Success(T())`;
  - one field: `.map`;
  - several: chain `.zip`, then destructure the nested record in a switch.

  Because `zip` collects failures, every field's failure is reported, not just the first.
