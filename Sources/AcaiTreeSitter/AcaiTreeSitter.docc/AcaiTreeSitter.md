# ``AcaiTreeSitter``

Shared Tree-sitter helpers the grammar-based parsers are built on. Reach for this only if you're
writing a new parser.

## Overview

Every non-Swift language plugin — [AcaiJS](/documentation/acaijs/),
[AcaiJVM](/documentation/acaijvm/), [AcaiDart](/documentation/acaidart/),
[AcaiPython](/documentation/acaipython/), and [AcaiCFamily](/documentation/acaicfamily/) — is built on
Tree-sitter. `AcaiTreeSitter` collects the plumbing they have in common so each grammar plugin can
focus on its own node mapping instead of re-implementing tree walking, source slicing, and the
recurring call-site / assignment extraction passes. It re-exports `SwiftTreeSitter`.

## The shape a plugin takes

Extraction splits in two, along the line where per-language variation actually lives.

**The algorithms are shared and live here**, each as a value you construct once and keep: the
body walks (``BodyWalker``, which gathers a body's ``BodyFacts`` in one pass, and the single-fact
``CallSiteResolver``, ``AssignmentResolver`` and ``FieldReadResolver``), the
receiver decision tree (``MemberCallResolver``), literal classification (``LiteralClassifier``), the
declared-type pre-pass (``TypeNamePrepass``) and error reporting
(``ParseDiagnosticsCollector``). ``TreeSitterGrammar`` holds the loaded grammar and runs the parse
pipeline around a plugin's extractor, so a parser's `parse(source:fileName:)` is one call. The declaration bookkeeping is shared too, one level up in
[DeclarationBuilder](/documentation/acaicore/declarationbuilder) and
[MemberIndex](/documentation/acaicore/memberindex) — they name no `Node`, so a SwiftSyntax parser
can use them as well.

**What a language writes** is the narrow adapter each of those algorithms is parameterised by:
``CallSiteSyntax`` (classify one node as a call; recognise one local binding) and
``AssignmentSyntax`` (classify one node as an assignment), plus the small data tables —
``LiteralNodeTypes``, ``MemberCallGrammar``, ``ModifierClassifier``'s keyword lookup, and the
branch-node types (``BranchNodeTypes``, or the set `Node.cyclomaticComplexity(branchKinds:)` takes).

``MemberCallResolver`` is parameterised one step further, by ``MemberReceiverSyntax``: a grammar
answers what shape a receiver expression has (``MemberReceiver``) and the decision tree stays one
implementation. A grammar that spells a member access as `object`/`field` children says so with a
``MemberCallGrammar`` and writes no adapter; one that nests or flattens its chains — Kotlin's
`navigation_expression`, Dart's sibling selectors — writes the decomposition instead.

Because an adapter is a stateless value rather than a protocol the extractor conforms to, a
plugin's own small collaborator types can be handed the same resolvers. Every plugin is built this
way; `AcaiPython` is the worked example: `PythonExtractor` owns a `DeclarationBuilder` and one
instance of each resolver, and conforms to nothing.

## Topics

### Writing a language's adapter

- ``CallSiteSyntax``
- ``AssignmentSyntax``
- ``SourceFileContext``
- ``LiteralNodeTypes``
- ``BranchNodeTypes``
- ``MemberCallGrammar``
- ``MemberReceiverSyntax``
- ``MemberReceiver``

### Shared extraction algorithms

- ``TreeSitterGrammar``
- ``BodyWalker``
- ``BodyFacts``
- ``CallSiteResolver``
- ``AssignmentResolver``
- ``FieldReadResolver``
- ``MemberCallResolver``
- ``LiteralClassifier``
- ``TypeNamePrepass``
- ``ParseDiagnosticsCollector``
- ``ModifierClassifier``
- ``CallSiteScope``
- ``ModifierInfo``
- ``TreeWalkCounters``
