#!/bin/sh
# Install Quicklisp in ~/quicklisp, and point later steps at it.
set -eu

native() { if command -v cygpath >/dev/null; then cygpath -m "$1"; else echo "$1"; fi; }

home=$(native "$HOME/quicklisp")
cd "$(mktemp -d)"
curl -fsSL https://beta.quicklisp.org/quicklisp.lisp -o quicklisp.lisp
echo "4a7a5c2aebe0716417047854267397e24a44d0cce096127411e9ce9ccfeb2c17  quicklisp.lisp" > sums
if command -v sha256sum >/dev/null; then sha256sum -c sums; else shasum -a 256 -c sums; fi
sbcl --non-interactive --no-userinit --load quicklisp.lisp \
  --eval "(quicklisp-quickstart:install :path \"$home/\")"
echo "QUICKLISP_HOME=$home" >> "$GITHUB_ENV"
