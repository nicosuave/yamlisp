#!/bin/sh
# Run the test suite with the local SBCL and the Quicklisp in $QUICKLISP_HOME or
# ~/quicklisp.
set -eu

# SBCL on Windows needs C:/... paths, not the shell's /c/... ones.
native() { if command -v cygpath >/dev/null; then cygpath -m "$1"; else echo "$1"; fi; }

root=$(native "$(cd "$(dirname "$0")/.." && pwd)")
quicklisp=$(native "${QUICKLISP_HOME:-$HOME/quicklisp}")

exec sbcl --noinform --non-interactive --no-sysinit --no-userinit \
  --load "$quicklisp/setup.lisp" \
  --eval "(push #p\"$root/\" asdf:*central-registry*)" \
  --eval '(ql:quickload "yamlisp/tests" :silent t)' \
  --eval '(asdf:test-system "yamlisp")'
