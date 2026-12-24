# yamlisp

Common Lisp written as valid YAML.

```yaml
- defun factorial:
    - [n]
    - if:
        - [<, n, 2]
        - 1
        - cl:*: [n, {factorial: {1-: n}}]

- format: [t, "10! = ~a~%", {factorial: 10}]
```

A yamlisp file is parsed by libyaml, turned into ordinary Common Lisp forms, and
evaluated or compiled by SBCL. Existing functions, macros, classes and packages
work directly, with no wrappers. Compiled YAML files are normal FASLs that Lisp
code can call.

## Install

Each [release](https://github.com/nicosuave/yamlisp/releases) has standalone
builds that need no SBCL:

| Platform | File |
|---|---|
| Linux x64, arm64 (glibc 2.35 or later) | `yamlisp-linux-x64.tar.gz`, `yamlisp-linux-arm64.tar.gz` |
| macOS 15 or later, Apple silicon and Intel | `yamlisp-macos-arm64.tar.gz`, `yamlisp-macos-x64.tar.gz` |
| Windows x64 | `yamlisp-windows-x64.zip` |

```sh
curl -fsSL https://github.com/nicosuave/yamlisp/releases/latest/download/yamlisp-macos-arm64.tar.gz | tar -xz
./yamlisp-macos-arm64/yamlisp -e '+: [1, 2]'
```

Keep the files in the folder together, and link to `yamlisp` from a directory on
your `PATH`. The macOS builds are not notarized, so macOS blocks a copy
downloaded with a browser. Use `curl` as above.

Loading libraries needs [Quicklisp](https://www.quicklisp.org) in `~/quicklisp`
or `$QUICKLISP_HOME`. yamlisp can install it:

```sh
curl -fsSLO https://beta.quicklisp.org/quicklisp.lisp
yamlisp -e '[{load: "quicklisp.lisp"}, {quicklisp-quickstart:install: }]'
```

### From source

`bin/yamlisp` uses a local SBCL, with libyaml and Quicklisp installed. Without
SBCL it uses a Docker image, which can see files under the current directory:

```sh
docker build -t yamlisp .
```

## Run

```sh
yamlisp examples/basics.yaml
yamlisp -e '+: [1, 2]'
yamlisp --expand examples/macros.yaml   # show the program as Lisp
```

Arguments after the file are in `yamlisp:*args*`.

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
    - !function string<
    - :key: !function string-downcase
```

To write a list that starts with a keyword, use a sequence. This is `(:use :cl)`:

```yaml
- - :use
  - :cl
```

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

**Reserved characters.** YAML gives these a meaning at the start of a scalar:
``- ? : , [ ] { } # & * ! | > ' " % @ ` ``. For names that start with one:

| Lisp | YAML |
|---|---|
| `:key` | `:key` in block style. Inside `[]` or `{}`, `\:key` |
| `*`, `>=`, `*print-base*` | `cl:*`, `cl:>=`, `cl:*print-base*` |
| `#'car` | `!function car` |
| `&rest` | `&rest`, as its own item |
| anything else, such as `*my-var*` or `#\a` | a backslash first: `\*my-var*`, `\#\a` |

**Tags.**

| Tag | Lisp |
|---|---|
| `!quote x` | `'x` |
| `!function f` | `#'f` |
| `!quasi x`, `!unquote x`, `!splice x` | `` `x ``, `,x`, `,@x` |
| `!lisp "(a b)"` | any Lisp text, read as is |

**Aliases.** `&name` and `*name` repeat a form, as in any YAML file.

### Watch for

- `#` after a space starts a comment. yamlisp rejects `- #'car` instead of reading
  it as `nil`. Write `!function car` or `\#'car`.
- Repeated mapping keys are invalid YAML and rejected. Use a sequence for
  repeated calls.
- `true`, `false`, `null`, `yes` and `no` are ordinary symbols. Use `t` and `nil`.
- PyYAML rejects a file that uses `&rest` twice, though that is valid YAML. To
  support it, write `cl:&rest`.

## Libraries

Forms are evaluated one at a time, so a file can load a library and then use its
symbols.

```yaml
- ql:quickload: :alexandria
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

The Docker image includes these libraries. Otherwise Quicklisp downloads them.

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

## Develop

```sh
scripts/test.sh                                                      # local SBCL
docker run --rm --entrypoint /opt/yamlisp/scripts/test.sh yamlisp    # Docker image
```

CI runs the tests on every pull request and on `main`. Pushing a tag such as `v0.1.0` builds the
binaries, tests each on a machine without SBCL, and publishes a release.
