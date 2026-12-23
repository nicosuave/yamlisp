FROM debian:trixie-slim AS base
RUN apt-get update \
 && apt-get install -y --no-install-recommends sbcl libyaml-0-2 libssl3 libsqlite3-0 curl ca-certificates \
 && rm -rf /var/lib/apt/lists/*
RUN curl -fsSL https://beta.quicklisp.org/quicklisp.lisp -o /tmp/quicklisp.lisp \
 && sbcl --non-interactive --load /tmp/quicklisp.lisp \
         --eval '(quicklisp-quickstart:install :path "/opt/quicklisp/")' \
 && rm /tmp/quicklisp.lisp
RUN sbcl --non-interactive --load /opt/quicklisp/setup.lisp \
         --eval '(ql:quickload (list :cffi :fiveam :alexandria :cl-ppcre :serapeum :com.inuoe.jzon))'
# Used by examples/libraries.
RUN sbcl --non-interactive --load /opt/quicklisp/setup.lisp \
         --eval '(ql:quickload (list :hunchentoot :cl-who :drakma :sqlite :sxql :esrap :trivia :lparallel))'

FROM base
ENV QUICKLISP_HOME=/opt/quicklisp LANG=C.UTF-8
COPY yamlisp.asd /opt/yamlisp/
COPY src /opt/yamlisp/src
COPY bin /opt/yamlisp/bin
COPY scripts /opt/yamlisp/scripts
COPY tests /opt/yamlisp/tests
COPY examples /opt/yamlisp/examples
RUN /opt/yamlisp/bin/yamlisp -e t
WORKDIR /work
ENTRYPOINT ["/opt/yamlisp/bin/yamlisp"]
