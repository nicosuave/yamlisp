#!/bin/sh
# Build dist/yamlisp-PLATFORM.tar.gz: an executable that needs no SBCL, with the
# shared libraries it uses beside it.
#
#   scripts/build-binary.sh PLATFORM        for example linux-arm64
#
# Needs SBCL, libyaml, and Quicklisp in $QUICKLISP_HOME or ~/quicklisp.
set -eu

platform=$1
root=$(cd "$(dirname "$0")/.." && pwd)
quicklisp=${QUICKLISP_HOME:-$HOME/quicklisp}
quicklisp=${quicklisp%/}
name=yamlisp-$platform
out=$root/dist/$name
rm -rf "$out" "$out.tar.gz"
mkdir -p "$out/lib" "$out/licenses"

lisp() { sbcl --noinform --no-sysinit --no-userinit --non-interactive "$@"; }

# Download and compile the dependencies. The build itself runs without
# Quicklisp, so that the executable uses the user's copy and not this one.
lisp --load "$quicklisp/setup.lisp" \
  --eval "(push #p\"$root/\" asdf:*central-registry*)" \
  --eval '(ql:quickload "yamlisp" :silent t)'

runtime=$(lisp --eval '(write-string (namestring (truename sb-ext:*runtime-pathname*)))')
core=$(lisp --eval '(write-string (namestring (truename sb-ext:*core-pathname*)))')

license() { # NAME DIRECTORY
  for file in "$2"/LICEN[CS]E* "$2"/License* "$2"/COPYING* "$2"/COPYRIGHT* "$2"/copyright; do
    if [ -f "$file" ]; then
      cp -L "$file" "$out/licenses/$1.txt"
      return
    fi
  done
  echo "no license file for $1 in $2" >&2
  exit 1
}

# The executable is a copy of this runtime with the Lisp image appended.
cp -L "$runtime" "$out/runtime"
chmod u+w "$out/runtime"

if [ "$(uname)" = Darwin ]; then
  cp -L "$(brew --prefix libyaml)/lib/libyaml.dylib" "$out/lib/libyaml.dylib"
  license libyaml "$(brew --prefix libyaml)"
  license sbcl "$(brew --prefix sbcl)"
  # Homebrew's SBCL links to libraries by their Homebrew path. Ship those too.
  otool -L "$out/runtime" | awk '$1 ~ "^/(opt/homebrew|usr/local)/" { print $1 }' |
    while read -r library; do
      file=$(basename "$library")
      cp -L "$library" "$out/lib/$file"
      chmod u+w "$out/lib/$file"
      license "${file%%.*}" "$(dirname "$(dirname "$library")")"
      install_name_tool -change "$library" "@loader_path/lib/$file" "$out/runtime"
    done
  codesign --force --sign - "$out/runtime"
else
  cp -L "$(ldconfig -p | awk '/libyaml-0\.so\.2 / { print $NF; exit }')" "$out/lib/libyaml.so"
  license libyaml /usr/share/doc/libyaml-0-2
  license sbcl /usr/share/doc/sbcl
fi

for library in alexandria babel cffi trivial-features; do
  license "$library" "$(ls -d "$quicklisp"/dists/quicklisp/software/"$library"[-_]* | head -1)"
done

SBCL_HOME=$(dirname "$core") YAMLISP_ROOT=$root QUICKLISP_HOME=$quicklisp \
  "$out/runtime" --core "$core" --noinform --no-sysinit --no-userinit \
  --non-interactive --load "$root/scripts/build-binary.lisp" --eval "(yamlisp::save #p\"$out/yamlisp\")"
rm "$out/runtime"

tar -czf "$out.tar.gz" -C "$root/dist" "$name"
ls -lh "$out.tar.gz"
