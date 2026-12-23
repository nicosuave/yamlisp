;;;; Loading and compiling YAML source files.

(in-package :yamlisp)

(defvar *form-line* nil
  "Line of the top-level form being processed.")

(defun call-with-top-level-forms (function text)
  "Read and pass each top-level form of TEXT to FUNCTION before reading the next.
Return the values from the last call."
  (let ((values '())
        (*form-line* nil))
    (loop for (line . thunk) in (top-level-units text)
          do (setf *form-line* line
                   values (multiple-value-list
                           (funcall function (funcall thunk)))))
    (values-list values)))

(defun load-yaml (path)
  "Like CL:LOAD, for a YAML source file."
  (let* ((*load-pathname* (merge-pathnames path))
         (*load-truename* (truename path))
         (*source* (namestring path))
         (*package* *package*)
         (*readtable* *readtable*))
    (call-with-top-level-forms
     #'eval (uiop:read-file-string path :external-format :utf-8))
    t))

;;; COMPILE-FILE only takes a file of Lisp text. Give it a stub in which each
;;; top-level form is `#.(next-unit)`, on the same line as in the YAML. The
;;; compiler reads one form, processes it, then reads the next, so IN-PACKAGE,
;;; DEFMACRO and EVAL-WHEN affect later forms exactly as in a Lisp file.

(defvar *units* '())
(defvar *yaml-path* nil)

(defun next-unit ()
  (setf *compile-file-pathname* *yaml-path*
        *compile-file-truename* (truename *yaml-path*))
  (funcall (cdr (pop *units*))))

(defun write-stub (units path)
  (with-open-file (out path :direction :output :if-exists :supersede)
    (loop with current = 1
          for (line) in units
          do (loop while (< current line)
                   do (terpri out)
                      (incf current))
             (format out "#.(yamlisp::next-unit) "))))

(defun compile-yaml-file (path &key (output-file (compile-file-pathname path)))
  "Like CL:COMPILE-FILE, for a YAML source file. Returns the same three values."
  (let* ((*yaml-path* (merge-pathnames path))
         (*source* (namestring path))
         (*units* (top-level-units
                   (uiop:read-file-string path :external-format :utf-8)))
         (output-file (merge-pathnames output-file)))
    (uiop:with-temporary-file (:pathname stub :type "lisp"
                               ;; Compiler messages name the stub.
                               :prefix (format nil "~a.yaml-" (pathname-name path)))
      (write-stub *units* stub)
      (with-compilation-unit (#+sbcl :source-namestring
                              #+sbcl (namestring *yaml-path*))
        (compile-file stub :output-file output-file)))))
