#!/bin/sh
# Check an archive from build-binary.sh on a machine without SBCL or Quicklisp.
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

mkdir "$work/archive" "$work/bin" "$work/home"
case $1 in
  *.zip)
    # Windows' own tar reads zip files; the one in Git Bash does not.
    "$(cygpath "$SYSTEMROOT")/System32/tar.exe" -xf "$(cygpath -w "$1")" \
      -C "$(cygpath -w "$work/archive")"
    mv "$work"/archive/* "$work/app"
    export PATH="$work/app:$PATH"
    root=$(cygpath -m "$root")
    USERPROFILE=$(cygpath -w "$work/home")
    export USERPROFILE
    ;;
  *)
    tar -xzf "$1" -C "$work/archive"
    mv "$work"/archive/* "$work/app"
    # Through a link, as a package manager would install it.
    ln -s "$work/app/yamlisp" "$work/bin/yamlisp"
    export PATH="$work/bin:$PATH"
    ;;
esac
export HOME="$work/home"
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
