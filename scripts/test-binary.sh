#!/bin/sh
# Check a tarball from build-binary.sh on a machine without SBCL or Quicklisp.
#
#   scripts/test-binary.sh dist/yamlisp-linux-arm64.tar.gz
set -eu

root=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

if command -v sbcl; then
  echo "SBCL is installed, so this would not prove the binary stands alone" >&2
  exit 1
fi

mkdir "$work/app" "$work/bin" "$work/home"
tar -xzf "$1" -C "$work/app" --strip-components 1
ln -s "$work/app/yamlisp" "$work/bin/yamlisp"
export HOME="$work/home"
export PATH="$work/bin:$PATH"
unset QUICKLISP_HOME SBCL_HOME
cd "$work"

expect() { # TEXT COMMAND...
  text=$1
  shift
  "$@" > output 2>&1 || true
  if grep -qF -- "$text" output; then
    echo "ok: $text"
  else
    echo "FAILED: $* did not print: $text" >&2
    cat output >&2
    exit 1
  fi
}

expect '10! = 3628800' yamlisp "$root/examples/basics.yaml"
expect 'countdown took' yamlisp "$root/examples/macros.yaml"
echo '- print: yamlisp:*args*' > args.yaml
expect '("--version" "x")' yamlisp args.yaml --version x
expect 'Quicklisp was not found' yamlisp "$root/examples/libraries/patterns.yaml"

curl -fsSL https://beta.quicklisp.org/quicklisp.lisp -o quicklisp.lisp
cat > install.yaml <<'YAML'
- load: "quicklisp.lisp"
- quicklisp-quickstart:install:
YAML
expect 'quicklisp installed' yamlisp install.yaml

expect '(+ (* A 1) 0) => A' yamlisp "$root/examples/libraries/patterns.yaml"
expect 'Hello, &lt;YAML&gt;' yamlisp "$root/examples/libraries/web.yaml"
expect '9592 primes' yamlisp "$root/examples/libraries/threads.yaml"

cat > system.yaml <<YAML
- ql:quickload: [\:alexandria, \:silent, t]
- asdf:load-asd: \#p"$root/examples/system/shapes.asd"
- asdf:load-system: "shapes"
- print: {shapes-report:report: }
YAML
expect '"7.14"' yamlisp system.yaml
