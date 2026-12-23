(defsystem "yamlisp"
  :description "Common Lisp written as valid YAML"
  :version "0.1.0"
  :depends-on ("cffi" "uiop")
  :pathname "src/"
  :serial t
  :components ((:file "package")
               (:file "libyaml")
               (:file "yaml")
               (:file "reader")
               (:file "compile")
               (:file "asdf")
               (:file "cli"))
  :in-order-to ((test-op (test-op "yamlisp/tests"))))

(defsystem "yamlisp/tests"
  :depends-on ("yamlisp" "fiveam"
               ;; Used by examples/libraries.
               "alexandria" "serapeum" "cl-ppcre" "com.inuoe.jzon"
               "hunchentoot" "cl-who" "drakma" "sqlite" "sxql" "esrap"
               "trivia" "lparallel")
  :pathname "tests/"
  :components ((:file "tests"))
  :perform (test-op (o c)
             (unless (symbol-call :fiveam :run! :yamlisp)
               (error "yamlisp tests failed"))))
