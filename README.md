# yamlisp

Common Lisp written as valid YAML.

```yaml
- defun factorial:
    - [n]
    - if:
        - [<, n, 2]
        - 1
        - \*: [n, {factorial: {1-: n}}]

- format: [t, "10! = ~a~%", {factorial: 10}]
```

A yamlisp file is parsed by libyaml, turned into ordinary Common Lisp forms, and
evaluated or compiled by SBCL. Existing functions, macros, classes and packages
work directly, with no wrappers. Compiled YAML files are normal FASLs that Lisp
code can call.

## Run

Without a local SBCL, build the Docker image once. `bin/yamlisp` then uses it and
can see files under the current directory.

```sh
docker build -t yamlisp .
bin/yamlisp examples/basics.yaml
bin/yamlisp -e '+: [1, 2]'
bin/yamlisp --expand examples/macros.yaml   # show the program as Lisp
```

With SBCL installed, it needs libyaml and Quicklisp (`QUICKLISP_HOME`, or
`~/quicklisp`). Arguments after the file are in `yamlisp:*args*`.

## Syntax

| YAML | Lisp |
|---|---|
| `[f, a, b]` | `(f a b)` |
| `f: [a, b]` | `(f a b)` |
| `f: a` | `(f a)` |
| `f:` | `(f)` |
| `f: {g: x}` | `(f (g x))` |
| `defun f: [[x], x]` | `(defun f (x) x)` |
| `[<, n, 1]: a` | `((< n 1) a)` |
| `:key: v` inside a list | `:key v` |
| `foo`, `42`, `1/2` | the same atom |
| `"foo"`, `'foo'`, `\|` and `>` blocks | a string |
| empty, `~`, `[]` | `nil` |
| `[a, ., b]` | `(a . b)` |

**Mappings.** Each pair is one list, `(key . values)`, placed in the surrounding
list. A pair whose key is a keyword adds the keyword and its value instead, which
is how keyword arguments and slot options are written:

```yaml
- sort:
    - names
    - \#'string<
    - :key: \#'string-downcase
```

To write a list that starts with a keyword, use a sequence: `[\:use, \:cl]`.
An unquoted key may hold several atoms. Quoted keys are strings.

**Let bindings and clauses.** A mapping inside a sequence gives a list of pairs:

```yaml
- let:
    - - x: 1
        y: {f: 2}
    - +: [x, y]
```

A sequence value supplies several elements, so `x: [f, 2]` is `(x f 2)`. For
`(x (f 2))`, write `x: {f: 2}`.

**Backslash.** YAML reserves some characters at the start of a scalar:
``- ? : , [ ] { } # & * ! | > ' " % @ ` ``. Put `\` before one to use it in Lisp:
`\*standard-output*`, `\>=`, `\-`, `\:key`, `\#'car`, `\#\a`, `\&rest`. In block
style, the keys `-:` and `:key:` need no backslash.

**Tags.**

| Tag | Lisp |
|---|---|
| `!quote x` | `'x` |
| `!function f` | `#'f` |
| `!quasi x`, `!unquote x`, `!splice x` | `` `x ``, `,x`, `,@x` |
| `!lisp "(a b)"` | any Lisp text, read as is |

**Aliases.** `&name` and `*name` repeat a form, as in any YAML file.

### Watch for

- `#` after a space starts a comment, so `- #'car` is silently `nil`. Write `\#'car`.
- Repeated mapping keys are invalid YAML and rejected. Use a sequence for
  repeated calls.
- `true`, `false`, `null`, `yes` and `no` are ordinary symbols. Use `t` and `nil`.
- `&rest` as its own item also works without a backslash, but PyYAML rejects a
  file that does this twice with the same name.

## Libraries

Forms are evaluated one at a time, so a file can load a library and then use its
symbols.

```yaml
- ql:quickload: \:alexandria
- print: {alexandria:flatten: !quote [1, [2, [3]]]}
```

Each program in [examples/libraries](examples/libraries) uses published libraries
as they are:

| Example | Libraries |
|---|---|
| [web](examples/libraries/web.yaml): serve and fetch an HTML page | Hunchentoot, CL-WHO, Drakma |
| [database](examples/libraries/database.yaml): query SQLite | cl-sqlite, SxQL |
| [parser](examples/libraries/parser.yaml): a calculator grammar | Esrap |
| [patterns](examples/libraries/patterns.yaml): simplify algebra | Trivia |
| [threads](examples/libraries/threads.yaml): count primes in parallel | lparallel |
| [logs](examples/libraries/logs.yaml): turn a log into JSON | cl-ppcre, Serapeum, Alexandria, jzon |

The Docker image includes these libraries. Others are downloaded when loaded.

An ASDF system can mix YAML and Lisp files, in either direction. See
[examples/system](examples/system/shapes.asd).

```lisp
(defsystem "shapes"
  :defsystem-depends-on ("yamlisp")
  :components ((:yamlisp-file "shapes")    ; shapes.yaml
               (:file "report")))          ; report.lisp
```

From Lisp: `yamlisp:load-yaml`, `yamlisp:compile-yaml-file` and
`yamlisp:read-forms`.

## Test

```sh
docker run --rm --entrypoint sbcl yamlisp --non-interactive \
  --load /opt/quicklisp/setup.lisp \
  --eval '(push #p"/opt/yamlisp/" asdf:*central-registry*)' \
  --eval '(ql:quickload "yamlisp/tests")' \
  --eval '(asdf:test-system "yamlisp")'
```
