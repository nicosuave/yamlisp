;;;; An ordinary ASDF system that mixes YAML and Lisp files.

(defsystem "shapes"
  :defsystem-depends-on ("yamlisp")
  :depends-on ("alexandria")
  :serial t
  :components ((:yamlisp-file "shapes")
               (:file "report")))
