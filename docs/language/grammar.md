# Canonical grammar

<!-- doc-id: KOVY-GRAMMAR -->
<!-- status: current -->

<a id="KOVY-GRAMMAR"></a>
This is the canonical syntax summary. It follows `src/parser/parser.nim` and
`src/parser/lexer.nim`; where the parser has a special case, the note below
the production is normative.

## Notation

```text
{ x }      zero or more
[ x ]      optional
x | y      alternative
"x"        literal token
```

`EOS` is a newline-derived or semicolon-derived statement separator. `INDENT`
and `DEDENT` are synthetic indentation tokens. `EOF` ends the file.

Inside `(...)` and `[...]`, newlines and leading whitespace are trivia: the
lexer does not produce `EOS`, `INDENT`, or `DEDENT` there. Commas still
separate array elements and arguments.

Comments start with `--` and run to the end of the line. They are removed by
the lexer and do not appear in the grammar; there are no block comments.

## Program

<a id="SYN-GRAMMAR-PROGRAM"></a>
```ebnf
program     = { statement } EOF ;
statement   = declaration
            | typeDecl
            | functionDecl
            | branch
            | whileStmt
            | "break"
            | "continue"
            | returnStmt
            | expression ;
```

A simple statement must be followed by `EOS`, `EOF`, or a dedent. The parser
has two current exceptions:

- after `branch`, `whileStmt`, `functionDecl`, or `typeDecl` it does not
  require an `EOS` if the next token is not one;
- a function declaration without `:` is a forward declaration even if the
  next statement starts on the same line.

An unexpected deeper indentation in statement position is `errIndent`; a
missing separator is `errSyntax`. See
[SEM-GRAMMAR-SEPARATORS](#SEM-GRAMMAR-SEPARATORS).

## Types

<a id="SYN-GRAMMAR-TYPES"></a>
```ebnf
type        = baseType { "*" | "[]"
                       | "(" [ typeArg { "," typeArg } [ "," ] ] ")" } ;
typeArg     = [ "mut" ] type ;
baseType    = "int" | "bool" | "void" | IDENT ;
```

- `IDENT` is accepted as a base type only when it names a type declared
  earlier in the same file with `type`. The parser keeps those names in a
  `TypeTracker`; there are no forward references and no qualified names.
- `*` is a pointer suffix and may repeat: `int**`.
- `[]` is a slice suffix and may repeat: `int[][]`.
- `(` after a type starts a function type; it is not grouping.
- A function type has the form `returnType(argType, ...)`.
- `mut` in a type argument wraps the following type: `int(mut int, int)`.
- The suffix loop may mix `*`, `[]`, and function types: `int(bool)*` is a
  pointer to a function; `int*(bool)` is a function returning `int*`;
  `int[]*` is a pointer to a slice.
- A `mut` at declaration level is written after the whole type and before the
  declared name, not before `int`.

## Declarations and functions

<a id="SYN-GRAMMAR-DECLARATIONS"></a>
```ebnf
declaration  = type [ "mut" ] IDENT [ "=" expression ]
               { "," IDENT [ "=" expression ] } ;

functionDecl = type [ "mut" ] IDENT "(" [ parameters ] ")"
               [ ":" block ] ;

typeDecl     = "type" IDENT ( "=" type | "as" type | ":" block ) ;

parameters   = parameterGroup { "," parameterGroup } [ "," ] ;
parameterGroup = type [ "mut" ] IDENT [ "=" expression ]
                 { "," IDENT [ "=" expression ] } ;
```

The parser distinguishes a function from a variable declaration by the token
after the first identifier: `(` means function declaration. A variable
declaration has no trailing comma; function parameters, call arguments, and
array literals do accept a trailing comma.

Parameters are grouped by a shared type. `int a, b, bool c` means two `int`
parameters and one `bool` parameter. A comma followed by an identifier
continues the current group; a comma followed by a type starts a new group.
Default values are parsed but rejected by sema with
`ERR-errDefaultForbidden`.

A function without `:` has no body and is a forward declaration. A function
with `:` must have a non-empty body (`ERR-errEmptyFunctionBody`).

A type declaration introduces one type name and is allowed only at global
scope. A declaration inside a function body, a branch, or a loop reports
`ERR-errTypeOutsideGlobal`.

- `type X = T` declares a new nominal type whose underlying type is `T`;
- `type X as T` declares `X` as an alias for `T`;
- `type X:` declares a nominal struct whose fields are the declarations in the
  block.

The `:` form always parses a block. The inline form `type X: int x` is valid
because it is a one-declaration block; `type X: int` is not valid. A struct
block accepts field declarations only. A `mut` field, a function declaration,
a nested `type` declaration, or any other non-field statement reports
`ERR-errIllformedField`. A field may have a constant initializer; any other
initializer reports `ERR-errNotCompileTimeValue`. Declared type names are
registered in source order and may be used in later types only; a `type X:`
body may refer to `X` itself behind a pointer, slice, or function type. See
[SYN-TYPE-DECL](types.md#SYN-TYPE-DECL) and
[SEM-TYPE-FIELDS](types.md#SEM-TYPE-FIELDS).

## Blocks

<a id="SYN-GRAMMAR-BLOCK"></a>
```ebnf
block        = ":" ( INDENT { statement } DEDENT | statement ) ;
```

An inline block is exactly one statement and must end at an `EOS`. An indented
block is a sequence of statements terminated by `DEDENT`; it may be empty for
`if` and `while`, but function bodies are checked separately. An inline
statement followed by an indented continuation is `errIndent`.

## Control statements

<a id="SYN-GRAMMAR-CONTROL"></a>
```ebnf
branch       = "if" expression block
               { "elif" expression block }
               [ "else" block ] ;

whileStmt    = "while" expression block ;

returnStmt   = "return" [ expression ] ;
```

`break` and `continue` take no operands. `return` omits its expression only
when the next token is already `EOS`; at a dedent or EOF, the parser tries to
parse an expression and can report `errExpressionExpected`. A trailing newline
before the dedent supplies the `EOS` in the usual case.

## Expressions

<a id="SYN-GRAMMAR-EXPRESSIONS"></a>
```ebnf
expression  = assignment ;
assignment  = orExpr [ "=" assignment ] ;
orExpr      = andExpr { "or" andExpr } ;
andExpr     = comparison { "and" comparison } ;
comparison  = additive { ( ">" | "<" | ">=" | "<=" | "==" | "!=" ) additive } ;
additive    = multiplicative { ( "+" | "-" ) multiplicative } ;
multiplicative = cast { ( "*" | "/" | "%" ) cast } ;
cast        = unary { "as" type } ;
unary       = ( "+" | "-" | "not" | "#" | "addr" ) unary | postfix ;
postfix     = primary { "(" [ expression { "," expression } [ "," ] ] ")"
                      | "[" expression "]"
                      | "[" expression ".." expression "]"
                      | "." IDENT } ;
primary     = NUMBER
            | IDENT
            | "true"
            | "false"
            | "(" expression ")"
            | allocExpr
            | arrayLiteral ;
```

`=` is right-associative. Comparison, `and`, `or`, addition,
multiplication, and `as` are left-associative. Unary operators bind tighter
than binary operators, and `as` binds tighter than `*`, `/`, and `%` but
looser than unary. The postfix chain also includes indexing `s[i]`, ranges
`s[a..b]`, and field access `s.len` or `p.x`. A postfix call binds tighter
than a unary operator, so `#p()` means `#(p())`, not `(#p)()`. Use `(#p)()`
to call through a function pointer.

`as` is parsed as a cast: `-x as int` is `(-x) as int`, `n * m as int` is
`n * (m as int)`, and `x as int as bool` is `(x as int) as bool`. Sema checks
the cast with `canCast` and nimgen emits a Nim `cast`; see
[SEM-TYPE-CASTS](types.md#SEM-TYPE-CASTS).

`/` is integer division and is emitted as Nim `div`. `%` is the integer
remainder and is emitted as Nim `mod`.

## Allocation and array literals

<a id="SYN-GRAMMAR-ALLOC-ARRAY"></a>
```ebnf
allocExpr   = "alloc" type
            | "alloc" expression "of" type ;

arrayLiteral = "[" [ expression { "," expression } [ "," ] ] "]"
               [ "of" type ] ;
```

`alloc int` is the shorthand for one element: it is parsed as if the count were
the literal `1`. `alloc expression of type` is the general form. Because the
short form triggers when the token after `alloc` is a type keyword, `alloc int
+ 1` is parsed as `(alloc int) + 1`, not as an allocation count expression.

The `of type` suffix on an array literal is optional. Without it, the element
type is inferred from the first element; an empty literal then has no type and
triggers `ERR-errArrayTypeRequired`. An array literal returns a slice `T[]`;
see [KOVY-SLICES](slices.md#KOVY-SLICES).

## Statement separators

<a id="SEM-GRAMMAR-SEPARATORS"></a>
### Separator rules

- Newlines and semicolons both produce `EOS`; repeated separators collapse.
- A missing `EOS` between two simple statements is `errSyntax`.
- Unexpected indentation after a statement is `errIndent`.
- A syntactic statement whose parse failed is replaced by an invalid node; the
  parser skips to the next `EOS`/`EOF`/dedent for recovery.
- The parser accepts a trailing comma in call arguments, function parameters,
  and array literals. It does not accept one in a variable declaration group.

## Related pages

- [Lexical structure](lexical.md#KOVY-LEXICAL)
- [Indentation](indentation.md#KOVY-INDENTATION)
- [Precedence table](../reference/precedence.md#REF-PRECEDENCE)
- [Expressions](expressions.md#KOVY-EXPRESSIONS)
- [Statements](statements.md#KOVY-STATEMENTS)