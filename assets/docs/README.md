<!-- assets/docs/README.md -->
# The editor's own docs

What the text editor's hover card says of a word when its language server
says nothing, or there is none (`plugin/src/worddocs.h`). One entry a line;
`tools/gen-docs.py` has the form of it.

| File | What | From | Licence |
|---|---|---|---|
| `qml.tsv` | Qt's QML types: their properties, signals and methods | The documentation of Qt 6.12 (Qt Qml, Qt Quick, Controls, Dialogs, Models). Copyright The Qt Company Ltd | GNU Free Documentation License 1.3, no invariant sections: `GFDL-1.3.txt` |
| `js.tsv` | JavaScript's built-in objects and functions | TypeScript's `lib.es*.d.ts`. Copyright (c) Microsoft Corporation | Apache License 2.0: `Apache-2.0.txt` |
| `rust.tsv` | Rust's keywords, primitive types and standard macros | The Rust standard library's `keyword_docs.rs` and `primitive_docs.rs`, and its `macros.rs` files. Copyright (c) The Rust Project Contributors | Apache License 2.0 (theirs is that or MIT) |
| `dotnet.tsv` | .NET's types, and the members of the commonest namespaces | The reference documentation in the .NET 11 SDK (`Microsoft.NETCore.App.Ref`). Copyright (c) .NET Foundation and Contributors | MIT: `MIT-dotnet.txt` |
| `words.tsv` | Keywords and constants of C, C++, C#, Java, JavaScript, Python, QML, Visual Basic, Nix, Lua, Go, CMake, SQL and the shell, with the commonest functions of the last six, and the parts of Rust's `macro_rules!` | Written for the shell | GPL-3.0-only, as the shell |

All but the last are changed from their sources: excerpts (the start of each
text), laid out as Markdown. They are data the shell reads, each under its
own licence, not part of its code. Make them again with, for instance:

    tools/gen-docs.py js "$(nix build --print-out-paths --no-link nixpkgs#typescript)/lib/typescript" > assets/docs/js.tsv

`words.tsv` is edited by hand.
