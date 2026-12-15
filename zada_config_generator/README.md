# zada_config_generator

The code generator for [zada_config](https://pub.dev/packages/zada_config). It writes `ConfigReader`s for classes,
enums and sealed classes marked with `@ConfigReadable()`. To use it, add it and `build_runner` to your
`dev_dependencies` and run `dart run build_runner build`. The
[zada_config README](https://pub.dev/packages/zada_config) shows how.

The rest of this page describes how the generator works, for anyone working on it.

## Overview

Generates `ConfigReader`s for `@ConfigReadable` builders: constructors, top-level functions, static methods and instance
methods; for sealed classes, read as unions of their subtypes; and for enums, read by name.

## Layout

| file | job | main types |
|---|---|---|
| `library_readers.dart` | Find the declarations in one library: its readers, builders, unions and enums, plus any misused annotations. | `Reader`, `ReadableBuilder`, `ReadableUnion`, `ReadableEnum`, `LibraryReaders` |
| `names.dart` | Write top-level names the way a library refers to them, through its existing imports. | `TopLevel`, `Ref`, `Names`, `Allocator` |
| `renames.dart` | Read a `@ConfigReadable(rename:)` mapper, and write the resulting names. | `Rename`, `RenameStep`, `KeyName` |
| `reader_scope.dart` | Work out which readers are visible to a library. | `ReaderScope` |
| `derivation.dart` | Work out how each parameter is read, from the readers in scope and the rules that combine them. | `Deriver`, `Derivation`, `Target` |
| `config_reader_generator.dart` | Write out the code for each generated reader. | `ConfigReaderGenerator`, `_Field` |

## Annotations

| annotation | on | meaning |
|---|---|---|
| `@ConfigReadable` | a class, enum, sealed class, constructor, builder function or hand-written reader | read this type, or read it with this builder or reader; `name:`, `discriminatorKey:` and `rename:` |
| `@ConfigName('x')` | a builder's parameter, a `@ConfigReadable` enum's value, a union's variant or one of its constructors | the name used in config: a key, a value's name or a tag; never renamed |
| `@ConfigField(...)` | a builder's parameter | how it's read: `reader:`, `defaultValue:`, `useDefault:`, `required:` |

Tagging a variant with `@ConfigName` doesn't declare a builder for it, so it keeps its private synthetic reader.

## Flow

`build.yaml` registers `configReaderBuilder` (`lib/builder.dart`), a `SharedPartBuilder` that runs `ConfigReaderGenerator`
on each library. `source_gen:combining_builder` then merges the output into the library's `.g.dart` part. For each library:

1. `LibraryReaders.of(library)` scans the library's annotated elements and sorts each `@ConfigReadable` into one of:
   - a hand-written **reader**: a variable, getter or function that gives a `ConfigReader`;
   - a **builder**: a constructor or function from which to generate a reader;
   - a **union**: a sealed class, read as one of its variants;
   - an **enum**, read by the name of one of its values;
   - a **problem**.

   `throwProblems()` stops generation if anything was misused. With more than one problem, each line starts with the
   `uri:line:column` of the element at fault.
2. If there are no builders, unions or enums, it outputs nothing.
3. `ReaderScope.of(library)` collects every reader nameable in the library: built-ins, the library's own readers
   (generated ones included), and readers reached through imports and exports. `Names` decides what can be named.
4. `Deriver.builder(readable)` derives a reader for every builder parameter, giving a `Build`. `Deriver.union(union)`
   derives a reader for every variant, giving a `Tagged`.
5. `_generate(build)` runs for each builder, and for each variant reader derived for a union:
   - if any derivation is unresolved, it reports all the failures together, with hints;
   - if the generated code mentions something that the library can't name, it reports that;
   - otherwise it emits one `final ConfigReader<T> $TReader = ConfigReader.configMap.mapResultWithCursor(...);`, with
     every name written the way the library refers to it, e.g. `z.ConfigReader` when zada_config is imported `as z`.

   Readers for instance methods are getters instead, collected into one extension per class (see below).
6. `_generateUnion(tagged)` runs for each union, and emits its reader (see below).
7. `_generateEnum(readable)` runs for each enum, and emits
   `final ConfigReader<E> $EReader = ConfigReader.byName<E>(E.values);`. An enum with `rename:`, or with
   `@ConfigName` on any value, gets `ConfigReader.choice` between its config names instead, even when every name comes
   out unchanged.

For example:

```dart
@ConfigReadable()
class Server(final String host, [ final int? port, final double timeout = 2.5, ]);
```

generates:

```dart
final ConfigReader<Server> $ServerReader = ConfigReader.configMap.mapResultWithCursor((cursor, _) {
  final $host = cursor.at('host').read(ConfigReader.string);
  final $port = cursor.at('port').read(ConfigReader.integer.optional);
  final $timeout = cursor.at('timeout').read(ConfigReader.doubleReader.withDefault(2.5));
  return $host.zip($port).zip($timeout).map((z) => switch (z) { ((final $host, final $port), final $timeout) => Server($host, $port, $timeout), });
});
```

A generated reader reads only a map, through `ConfigReader.configMap`. Like a built-in reader, it rejects an explicit
`null`, or a scalar or list, with one `WrongTypeFailure`. Otherwise a builder whose fields all have defaults would build
`Server` from them. A field that accepts `null` reads it at its use site, with `.nullable` or `.optional`, because those
combinators handle `null` before the reader runs. A builder returning `T?` gets a `ConfigReader<T?>`, which keeps a
`null` the builder returns.

### Instance readers

An instance method builder is called on an instance, so its reader is a getter in a generated extension:

```dart
class Paths(final String root) {
  @ConfigReadable()
  Location location(String path) => Location('$root/$path');
}
```

generates:

```dart
extension $PathsReaders on Paths {
  ConfigReader<Location> get $LocationReader => ConfigReader.configMap.mapResultWithCursor((cursor, _) {
    final $path = cursor.at('path').read(ConfigReader.string);
    return $path.map(($path) => this.location($path));
  });
}
```

and is read with `Paths('/srv').$LocationReader`.

- Hand-written readers can be instance members too: fields, getters and functions of the three reader shapes.
- An instance reader can only be used by builders on its own class. Other builders, including ones on subclasses, can't
  see it.
- In those builders, the class's unnamed instance readers shadow unnamed readers that aren't instance members, built-ins
  included, the way a member hides a top-level declaration of the same name.
- Members are called through an explicit `this`, because a bare name in an extension finds top-level declarations
  before the class's members. The output ignores `unnecessary_this` for that reason.
- Instance members of extensions are rejected. The extension for a generic class has the class's type parameters, so
  instance readers and builders can use them: `extension $BoxReaders<T extends num> on Box<T>`. A field of type `T`
  needs a reader for `T` in scope, such as an instance `ConfigReader<T>`.
- An extension getter can't override or implement a member. When a class has to provide a reader for an interface,
  forward to the generated one:

  ```dart
  @override
  ConfigReader<Location> get locations => $LocationReader;
  ```

### Unions

`@ConfigReadable` on a sealed class reads it as a union of its direct subtypes, its variants:

```dart
@ConfigReadable()
sealed class Shape {}

final class Circle(final double radius) extends Shape;

@ConfigName('square')
final class Square(final double side) extends Shape;
```

generates:

```dart
final ConfigReader<Circle> _$CircleReader = ConfigReader.configMap.mapResultWithCursor((cursor, _) { ... });

final ConfigReader<Square> _$SquareReader = ConfigReader.configMap.mapResultWithCursor((cursor, _) { ... });

final ConfigReader<Shape> $ShapeReader = ConfigReader.tagged({
  'Circle': _$CircleReader,
  'square': _$SquareReader,
});
```

- **Tagging.** By default a union is tagged by key: `{ "Circle": { "radius": 1.0 } }`, read with
  `ConfigReader.tagged`. With `@ConfigReadable(discriminatorKey: 'type')`, it's tagged by a field of the variant's own
  map: `{ "type": "Circle", "radius": 1.0 }`, read with `ConfigReader.taggedBy`.
- **Tags.** A variant's tag is the `@ConfigName` on the variant or one of its constructors, or else its class name,
  renamed by the union's `rename:`. Two variants can't share a tag.
- **Variant readers.** Each variant is read by its unnamed reader in scope, the way a field of its type would be: a
  hand-written reader, a builder, `ByName` for an enum, or another union for an annotated sealed variant. With none, a
  private `_$VariantReader` is generated from the constructor that a class-level `@ConfigReadable` would pick, and
  `@ConfigName` and `@ConfigField` work on that constructor's parameters. It's generated once per library, however
  many unions include the variant.
- **Rejected:** a sealed class without subtypes; generic, mixin and extension type variants; an unannotated sealed
  variant, since it's a union that has to say how it's tagged; and in a union tagged by a field, variants that can't
  share the map with the tag: enums, unions tagged by key or by the same field, and builders with a parameter reading the
  tag's key.
- `@ConfigReadable` on a factory of a sealed class makes that factory the class's builder, as for any other class; only
  a class-level annotation makes a union.

### Renames

`@ConfigReadable(rename: mapper)` maps default names to the names used in config: a builder's parameter names, an
enum's value names, and a union's variant class names. Without it, config uses the Dart names.

```dart
@ConfigReadable(rename: KeyMapper.kebab)
enum Theme { darkMode, @ConfigName('hc') highContrast }

@ConfigReadable(rename: KeyMapper.snake)
class Site(final String siteName, @ConfigName('LOG') final Level logLevel);
```

generates:

```dart
final ConfigReader<Theme> $ThemeReader = ConfigReader.choice(ConfigReader.string, {'dark-mode': Theme.darkMode, 'hc': Theme.highContrast});
// in $SiteReader:
final $siteName = cursor.at('site_name').read(ConfigReader.string);
final $logLevel = cursor.at('LOG').read($LevelReader);
```

- **Mappers.** A `KeyMapper` is a const object: a built-in (`camel`, `pascal`, `snake`, `kebab`, `screamingSnake`,
  `upper`, `lower`), `KeyMapper.of(f)` for any top-level or static `String Function(String)`, or
  `KeyMapper.chain([...])` of several in turn. An annotation needs `chain`, since `then` is a method call and so isn't
  const.
- **When they run.** Built-in steps are applied while generating, up to the first `of` step, so a chain of built-ins
  gives literal names. The generated code calls the rest:
  `KeyMapper.chain([ KeyMapper.snake, KeyMapper.of(trimmed) ])` gives `cursor.at(trimmed('site_name'))`, and a
  built-in after an `of` step is called as `KeyMapper.upper(...)`.
- **Explicit names win.** A name from `@ConfigName`, on a parameter, an enum value or a variant, isn't renamed.
- **No inheritance.** A rule applies only to its own declaration: not to the builders, enums or unions read by that
  declaration, nor to the `_$VariantReader`s derived for a union, which every union including the variant shares.
- **Clashes.** Two names known while generating can't be the same: parameters' keys, enum values' names and union
  tags. Names computed by a custom function are checked when the reader is first used, by zada_config's `$distinctKeys`,
  which builds the enum's or union's map; parameters' computed keys aren't checked.

## Models

### `Reader`

Any reader that the generator can reference, whether hand-written, built-in or generated. It's plain data:

- `type` is always non-null. Nullability is the separate `nullable` flag.
- `name` comes from `@ConfigReadable(name:)`. A `null` name means the reader is the unnamed default reader for its type.
- `ref` is where it's declared (see `Ref` below). An instance reader's `receiver` is the class that owns it;
  `usableOn(owner)` says whether a builder on `owner` can use it.
- `shape` says how to turn the `ref` into a `ConfigReader`:

  | `shape` | the declaration | the expression |
  |---|---|---|
  | `value` | is a reader | the reference itself |
  | `call` | is a no-argument function returning one | the reference plus `()` |
  | `cursor` | is a `(ConfigCursor) → ConfigResult` | the reference wrapped in `ConfigReader(...)` |

- `expression(allocator)` builds the source text, with names written by the `Allocator`.
- `location` is used only in error messages.

### `TopLevel` and `Ref`

A `TopLevel` is a top-level name in a library, given as the library's URI and the name. The name may not exist as an
element yet: generated readers in imported libraries are still to be generated when a library that uses them is
built. zada_config's own names (`ConfigReader`, `Success`, `ConfigFallbackBehavior`, and the extension behind
`withDefault`) are `TopLevel`s of `package:zada_config/zada_config.dart`.

A `Ref` is how generated code refers to a declaration:

- `TopLevelRef(symbol, member)` is a top-level name, followed by a static member when there is one: `Defaults.port`, or
  `ConfigReader.string` for a built-in.
- `ThisRef(receiver, member)` is an instance member, written `this.member`.

### `ReadableBuilder`

A builder for generating a reader: `builder`, the `type` it builds, `nullable`, `name`, and the `rename` for its
parameters' keys.

- `readerName` is `$TypeReader`, or `$TypeReader$name` for a named builder.
- `invocation` is how the generated code calls the builder:

  | builder | `invocation` |
  |---|---|
  | unnamed constructor | `Type` |
  | named constructor | `Type.name` |
  | static method | `Owner.method` |
  | instance method | `this.method` |
  | top-level function | `function` |

- `receiver` is the class that owns an instance method, and `null` for every other builder.
- `label` is how messages refer to the builder: `invocation`, except `Owner.method` for an instance method.

- `reader` is the `Reader` describing the generated reader. It's added to the library's readers, so builders can use
  each other, both within a library and across imports.
- A `synthetic` builder reads a union's variant that has no reader of its own. It has no annotation, and its
  `readerName` is the private `_$TypeReader`.

### `ReadableUnion`

A sealed class `element`, with its `name`, its `discriminatorKey` (`null` when tagged by key) and its `variants`. Each
`Variant` is a direct subtype and its `tag`. Its `readerName` and `reader` work like a `ReadableBuilder`'s, so a union is the
default reader for its type.

### `ReadableEnum`

An enum `element`, its `name`, and its `values`, each with its config name as a `KeyName`. Its `readerName` and `reader`
work like a `ReadableBuilder`'s, so an annotated enum is read by its generated reader rather than by `ByName`, and a `name:`
makes it a named reader. `renamed` says whether it has `rename:` or a `@ConfigName` on any value.

### `Rename` and `KeyName`

A `Rename` holds the `KeyMapper` constant given by `@ConfigReadable(rename:)`, with chains flattened into `steps`.
Each step is a `BuiltInStep`, holding the built-in mapper and its constant's name, or a `CustomStep`, holding the `Ref`
of the function wrapped by `KeyMapper.of`. `Rename.of` reads them from the constant, and looks a built-in up in
`KeyMapper.builtIns` by the name of its constant, so a built-in added to zada_config needs no change here.

A `KeyName` is a name used in config. `KeyName.of(name, rename)` applies the built-in steps up to the first custom
one, giving a `LiteralName` when that's all of them, and otherwise a `RenamedName` whose `expression` calls the rest
in turn. `literal` is the name when it's known while generating, and clash checks compare these. Clashes are described
by zada_config's `$repeatedKeys`, the helper also used by `$distinctKeys` at runtime, so both report them the same
way: `'a' (one, three)`.

### `LibraryReaders`

The result of scanning one library: `builders`, `unions`, `enums`, `readers` and `problems`. It's cached per
`LibraryElement`, so imported libraries are scanned once.

### `Derivation`

How a value is read, as a tree of readers and declarations rather than text. `resolved` says whether it has no
`Unresolved` leaf, and `expression(allocator)` writes a resolved tree as source text.

- `Declared` is a reader in scope, declared with `@ConfigReadable` or built in.
- `Collection` reads a list's, set's or iterable's items, or a map's values, with its own `Derivation`, wrapped in
  `ConfigReader.listOf`, `ConfigReader.setOf` or `ConfigReader.mapOf`.
- `ByName` reads an enum with `ConfigReader.byName<Enum>(Enum.values)`, using the field's declared type, so
  the enum can be written through its typedef. The type argument is explicit because a union's map would otherwise
  infer it from its context.
- `Build` is a builder with a `Field` for each builder parameter. `unresolved` lists the fields that have no reader.
  A `Field` is everything known about one parameter: its `FieldOptions` (the options of its `@ConfigName`
  and `@ConfigField`, parsed once), its
  `Target`, and its `Derivation`.
- `Tagged` is a union with a `Derivation` for each variant.
- `Unresolved` leaves say why no reader was found:
  - `Ambiguous` means several unnamed readers match.
  - `UnknownName` means `@ConfigField(reader: 'x')` names a reader that isn't in scope.
  - `WrongType` means the named reader reads a different type.
  - `OtherReceiver` means the named reader is an instance reader of a different class.
  - `Missing` means no unnamed reader matches.
  - `Unbuildable` means a variant has no reader and none can be generated, with the reason.

  A name unwritable in the library isn't a leaf; the `Allocator` reports it while the tree is written.

## Key functions

### Scanning (`LibraryReaders`)

- `_annotatable` lists every element that could carry an annotation: types, their members, constructors, top-level
  declarations, and all of their parameters.
- `_declare` returns the declaration of one annotated element, a `_BuilderDeclaration`, a `_ReaderDeclaration`, a
  `_UnionDeclaration`, an `_EnumDeclaration` or a `_DeclarationFailure`, and the constructor adds it to `builders`,
  `readers`, `unions`, `enums` or `problems`:
  - classes, constructors, and functions that aren't readers become builders, through `_declareClass`,
    `_declareConstructor` and `_declareFunction`;
  - sealed classes become unions, through `_declareUnion`. It finds the direct subtypes with `_subtypesOf`, tags each
    with `_tagsOf`, from `@ConfigName`, and rejects unreadable variants and repeated or shared tags;
  - enums become `ReadableEnum`s, through `_declareEnum`, which names each value and rejects generic enums and values
    sharing a name;
  - `rename:` is parsed by `Rename.of`, and rejected on hand-written readers;
  - `discriminatorKey:` anywhere but a sealed class is rejected;
  - setters, instance members of extensions, generic classes and their constructors, and generic functions are
    rejected;
  - anything else matched by `_shapeOf` becomes a `Reader`, through `_declareReader`, and no match is a failure.

  `_declare` makes the checks that apply to every kind (the reader name and where the annotation is placed), and
  dispatches. Each `_declare*` helper checks what's specific to its kind, then declares.
- `_shapeOf` recognises a reader's `shape` from the type of a reference to it: a variable's type, a getter's return
  type, or a function's tear-off type. So a variable or getter holding a `ConfigReader<T> Function()` has the `call`
  shape, and one holding a `ConfigResult<T> Function(ConfigCursor)` has the `cursor` shape. Nullable types aren't
  readers.
- `classConstructor` picks the constructor for a class-level annotation, and for a derived variant reader: primary
  first, then unnamed, then the only callable constructor.
- The final checks cover:
  - `@ConfigName` and `@ConfigField` placement, at most one of each per element. Both go on builders' parameters,
    including those of the constructors picked by `classConstructor` for unions' variants. `@ConfigName` also goes on the
    values of `@ConfigReadable` enums, and on unions' variants and their constructors (`_isNamedInConfig`);
  - reader names, which are unique per library regardless of type;
  - one unnamed reader per type and nullability among the readers that aren't instance members, and separately among
    each class's instance readers, which shadow the others;
  - unique generated reader names, per class for instance readers.

  Each groups readers by a key with `clashes`, which is also used by `ReaderScope`.

### Names (`Names`, `Allocator`)

- `Names.of(library)` walks the library's imports once, following exports recursively and guarding against cycles. For
  each library reached, it records the import that reaches it and the `show`/`hide` filters along the way.
- `of(symbol)` is how the library writes a `TopLevel`, cached per symbol:
  - the bare name for the library's own declarations, private ones included;
  - otherwise the name, or `prefix.name`, through the first import that reaches the symbol's library with filters that
    allow the name;
  - an unprefixed import is skipped when the library declares the same name, generated readers included, since that
    declaration would be used instead;
  - `null` when no import is left, which includes private names.

  Two imports exposing different declarations under the same name aren't checked: the generated code is then
  ambiguous, and the compiler reports it.
- `visible(symbol)` says whether an extension is in scope at all, since its members apply through any import, prefixed
  or not.
- `staticReference(element, written)` is how generated code reaches a class's static members: the class's own name, or
  else the typedef used to write the type, when that typedef has no type parameters.
- `typeSource(type)` writes a type, naming each class in it by the class's own name, or else by the typedef used to
  write it, including type arguments, records and `?`. It's `null` when some part can't be named.
- An `Allocator` writes one piece of generated code. It writes names through `Names`. For a name unwritable in the
  library, it writes the bare name and adds the symbol to `unnamed`, the way code_builder's allocator collects imports.

### Scope (`ReaderScope`)

- The constructor gathers the built-ins and the readers of the library and of every library reached by `Names`. It
  keeps those nameable in the library: a `TopLevelRef` that `Names.of` can write, or a `ThisRef` of the library's own class.
  It then repeats the name-uniqueness check over everything visible.
- `named(name)` finds a reader by name.
- `defaultsFor(target, receiver)` gathers the unnamed readers that are `usableOn(receiver)` and pass `accepts`. If any
  of them are `receiver`'s instance readers, only those are kept. Then, if a nullable candidate exists for a nullable
  target, only the nullable ones are returned. So an unnamed builder returning
  `T?` becomes the default for `T?` fields in scope. Give it a `name:` to use it only where `@ConfigField(reader:)`
  asks for it.

### Derivation (`Deriver`)

- `field(parameter, receiver)` builds the `Field` for one parameter of a builder on `receiver`, which is `null` unless
  the builder is an instance method:
  - **With `@ConfigField(reader: 'x')`**, it finds the reader by name, then checks it with `fits`.
  - **Without**, it calls `derive`.
- `derive(target, receiver)` applies the rules in order:
  1. exactly one of `defaultsFor` gives `Declared`, and more than one gives `Ambiguous`;
  2. a `List<E>`, `Iterable<E>`, `Set<E>` or `Map<String, E>` gives a `Collection`, deriving `E` the same way and
     adding `.nullable` for a nullable `E`. An `Iterable` is read as a list, and a `Set` fails on a
     repeated item. This repeats for nested collections, and a declared reader for the collection type always comes
     first;
  3. an enum without type parameters gives `ByName`;
  4. anything else is `Missing`.
- `union(union)` gives a `Tagged`, with `variant(element)` for each variant: `derive` without a receiver, and when
  that's `Missing`, a derived `Build` from `classConstructor`. A sealed variant, or a class without a usable
  constructor, is `Unbuildable` instead.
- Derivations work on a `Target`: the type promoted to non-null, whether it's nullable, whether its reader may produce
  `null`, and the declared type for messages. `field` builds one for a parameter and `itemTarget` for a collection's
  items.
- `accepts` and `fits` do the type matching:
  - `accepts` is used for default readers and requires the exact type.
  - `fits` is used for named readers and allows a subtype, since naming a reader is an explicit choice.
  - Both refuse a nullable reader for a target that can't take `null`.
- `globalReaders` is used only for error messages. It scans every non-SDK library plus the package's `lib/`, so an error
  can say "found X in Y, import it here".

### Code output (`ConfigReaderGenerator`)

- `_generateAll` groups the builders by `receiver`, wrapping each class's readers in its `$OwnerReaders` extension. The
  variant readers derived for unions come next, once per class, then the unions, then the enums.
- `_generate` checks one builder's `Build`, then writes its reader. Each check throws on a problem, and each needs the
  ones before it to have passed:
  1. the reader's own parts: `ConfigReader`, and `Success` for a builder without fields;
  2. the reader's declared type, the builder's return type written with `typeSource`;
  3. unresolved fields, explained by `_Diagnosis`;
  4. parameters reading the same key, among the keys known while generating;
  5. invalid defaults, from `_Field.problem`;
  6. names that need an import. Each field is written with its own `Allocator`, so the problem is reported against
     its field, e.g. `mode (Mode): Mode (package:a/modes.dart) needs an import here`.

  `_failAll` reports a check's problems under one header that counts them.
- `_keyed` writes a union's or enum's map of names: a map literal when every name is a literal, and otherwise
  `$distinctKeys([...])`, a helper exported by zada_config for generated code, which checks the names computed by a
  custom rename. Each of its entries is `(label, name, value)`, labelled with the variant's or value's own name, so the
  error names every shared key and the entries sharing it: `keys must be distinct: 'a' (alpha, apple), 'b' (bravo, beta)`.
- `_generateUnion` checks one union's `Tagged`, then writes `ConfigReader.tagged({...})` or
  `ConfigReader.taggedBy(key, {...})`, with each variant's tag and reader:
  1. unresolved variants, explained by `_Diagnosis`; a derived variant's own fields were checked by `_generate`;
  2. for a union tagged by a field, variants that can't be read beside the tag, from `_besideTag`. `_local` looks
     through a reader generated in this library to the builder, union or enum behind it, so their parameters and
     tagging can be checked. A key computed by a custom rename isn't known, so it isn't compared with the tag;
  3. names that need an import.
- `_Diagnosis` walks an unresolved `Derivation` down to its leaf, and turns it into a message with a hint:
  - for `UnknownName`, whether the name exists elsewhere and needs importing;
  - for `OtherReceiver`, and for `Missing` when only another class's instance reader matches, that the reader is only
    usable on its class;
  - for `Missing`, which named readers could be picked, or that the type needs a `@ConfigReadable`;
  - for a `Collection`, the item type, followed by the item's own reason;
  - for `Unbuildable`, its reason.
- `_Field` generates one `Field`, adding its `@ConfigField(defaultValue:)` expression, which needs the AST:
  - `local` is the `$name` variable;
  - `readExpression` is `cursor.at(key).read(reader + combinator)`, where `key` is the `KeyName`'s
    expression. The combinator follows Dart's parameter rules:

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

## Tests

- `test/generator/` checks the generated code and errors without compiling them. Each test's input is a Dart library
  in `test/inputs/<test file>/`, so the analyzer and the IDE check it like any other code. The test files share
  `helpers.dart`:
  - `final inputs = Inputs('unions');` at the top of `main` names the folder.
  - `inputs.output(name, (output) { ... })` builds the input and passes the generated code, without whitespace, for
    `code(...)` matchers; `inputs.error(name, (error) { ... })` expects the build to fail and passes its errors;
    `inputs.build(name, (result) { ... })` passes the whole build result.
  - A test's input is named after the test, or after `inputName:` when tests share one. Either name becomes a file
    name with `slug`: snake case, without apostrophes, so a string constant can serve as one test's name and another's
    `inputName:`.
  - An input is `<slug>.dart`, or a directory `<slug>/` holding `input.dart` and its imported libraries. It's built
    as package `a`, with `input.dart` as `package:a/input.dart`, once per test file however many tests use it.
  - A missing input fails its test, listing the paths searched, and an input not used by any test fails the file.
- `test/fixtures/` holds libraries for which `build_runner` generates readers, and `generated_readers_test.dart` runs
  those readers against real config.
