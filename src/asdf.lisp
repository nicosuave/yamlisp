;;;; ASDF support: (:yamlisp-file "name") compiles name.yaml in a system.

(in-package :yamlisp)

(defclass yamlisp-file (asdf:cl-source-file)
  ()
  (:default-initargs :type "yaml"))

(defmethod asdf:perform ((o asdf:compile-op) (c yamlisp-file))
  (let ((output (first (asdf:output-files o c))))
    (ensure-directories-exist output)
    (multiple-value-bind (fasl warnings-p failure-p)
        (compile-yaml-file (asdf:component-pathname c) :output-file output)
      (uiop:check-lisp-compile-results fasl warnings-p failure-p
                                       "~/asdf-action::format-action/"
                                       (list (cons o c))))))

(defmethod asdf:perform ((o asdf:load-source-op) (c yamlisp-file))
  (load-yaml (asdf:component-pathname c)))

;; Lets a DEFSYSTEM name the class with a keyword.
(setf (find-class 'asdf::yamlisp-file) (find-class 'yamlisp-file))
