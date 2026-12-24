#!/bin/sh
# Build dist/yamlisp-PLATFORM.tar.gz (.zip on Windows): an executable that needs
# no SBCL, with the shared libraries it uses.
#
#   scripts/build-binary.sh PLATFORM        for example linux-arm64
#
# Needs SBCL, libyaml, and Quicklisp in $QUICKLISP_HOME or ~/quicklisp. On
# Windows, run it in an MSYS2 UCRT64 shell.
set -eu

# SBCL on Windows needs C:/... paths, not the shell's /c/... ones.
native() { if command -v cygpath >/dev/null; then cygpath -m "$1"; else echo "$1"; fi; }

platform=$1
root=$(native "$(cd "$(dirname "$0")/.." && pwd)")
quicklisp=$(native "${QUICKLISP_HOME:-$HOME/quicklisp}")
quicklisp=${quicklisp%/}
name=yamlisp-$platform
out=$root/dist/$name
case $(uname) in
  Darwin | Linux) exe= ;;
  *) exe=.exe ;;
esac
runtime=$out/runtime$exe
rm -rf "$out" "$out.tar.gz" "$out.zip"
mkdir -p "$out/lib" "$out/licenses"

lisp() { sbcl --noinform --no-sysinit --no-userinit --non-interactive "$@"; }

# Download and compile the dependencies. The build itself runs without
# Quicklisp, so that the executable uses the user's copy and not this one.
lisp --load "$quicklisp/setup.lisp" \
  --eval "(push #p\"$root/\" asdf:*central-registry*)" \
  --eval '(ql:quickload "yamlisp" :silent t)'

core=$(lisp --eval '(write-string (namestring (truename sb-ext:*core-pathname*)))')

license() { # NAME DIRECTORY
  for license_file in "$2"/LICEN[CS]E* "$2"/License* "$2"/COPYING* "$2"/COPYRIGHT* "$2"/copyright; do
    if [ -f "$license_file" ]; then
      cp -L "$license_file" "$out/licenses/$1.txt"
      return
    fi
  done
  echo "no license file for $1 in $2" >&2
  exit 1
}

# The executable is a copy of this runtime with the Lisp image appended.
cp -L "$(lisp --eval '(write-string (namestring (truename sb-ext:*runtime-pathname*)))')" "$runtime"
chmod u+w "$runtime"

case $(uname) in
  Darwin)
    cp -L "$(brew --prefix libyaml)/lib/libyaml.dylib" "$out/lib/libyaml.dylib"
    license libyaml "$(brew --prefix libyaml)"
    # SBCL comes from Homebrew, or from its own installer in /usr/local.
    if brew list sbcl >/dev/null 2>&1; then
      license sbcl "$(brew --prefix sbcl)"
    else
      license sbcl /usr/local/share/doc/sbcl
    fi
    # Homebrew's SBCL links to libraries by their Homebrew path. Ship those too.
    otool -L "$runtime" | awk '$1 ~ "^/(opt/homebrew|usr/local)/" { print $1 }' |
      while read -r library; do
        file=$(basename "$library")
        cp -L "$library" "$out/lib/$file"
        license "${file%%.*}" "$(dirname "$(dirname "$library")")"
        install_name_tool -change "$library" "@loader_path/lib/$file" "$runtime"
      done
    codesign --force --sign - "$runtime"
    ;;
  Linux)
    cp -L "$(ldconfig -p | awk '/libyaml-0\.so\.2 / { print $NF; exit }')" "$out/lib/libyaml.so"
    license libyaml /usr/share/doc/libyaml-0-2
    license sbcl /usr/share/doc/sbcl
    ;;
  *)
    licenses=$MINGW_PREFIX/share/licenses
    cp "$MINGW_PREFIX/bin/libyaml.dll" "$out/lib/libyaml.dll"
    license libyaml "$licenses/libyaml"
    license sbcl "$licenses/sbcl"
    # Windows looks for an executable's DLLs beside it.
    ldd "$runtime" | awk -v prefix="$MINGW_PREFIX/" 'index($3, prefix) == 1 { print $3 }' |
      while read -r library; do
        cp "$library" "$out/"
        package=$(pacman -Qqo "$library")
        package=${package#"$MINGW_PACKAGE_PREFIX-"}
        license "$package" "$licenses/$package"
      done
    ;;
esac

for library in alexandria babel cffi trivial-features; do
  license "$library" "$(ls -d "$quicklisp"/dists/quicklisp/software/"$library"[-_]* | head -1)"
done

SBCL_HOME=$(dirname "$core") YAMLISP_ROOT=$root QUICKLISP_HOME=$quicklisp \
  "$runtime" --core "$core" --noinform --no-sysinit --no-userinit \
  --non-interactive --load "$root/scripts/build-binary.lisp" \
  --eval "(yamlisp::save #p\"$out/yamlisp$exe\")"
rm "$runtime"

cd "$root/dist"
if [ "$exe" ]; then
  zip -qr "$name.zip" "$name"
else
  tar -czf "$name.tar.gz" "$name"
fi
ls -lh "$name".*
