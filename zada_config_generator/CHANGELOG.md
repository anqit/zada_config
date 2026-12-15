## 0.1.0

First release.

- Generates readers for classes, constructors, factory and builder functions, enums and sealed classes marked with
  `@ConfigReadable()`.
- Supports renaming with `KeyMapper`, per-parameter settings with `@ConfigName` and `@ConfigField`, and hand-written
  readers for types you can't annotate.
