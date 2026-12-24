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

;;; SBCL's reports say which definition they are about, but name no file for EVAL
;;; and the stub below for COMPILE-FILE. Name the YAML file and line instead.

(defun starts-with-p (prefix line)
  (uiop:string-prefix-p prefix line))

(defun print-messages (buffer line stream)
  "Copy the compiler messages in BUFFER, for the form at LINE, to STREAM."
  (let* ((text (get-output-stream-string buffer))
         (lines (remove-if (lambda (line) (starts-with-p "; file: " line))
                           (uiop:split-string text :separator '(#\Newline)))))
    (when (some (lambda (line) (starts-with-p "; in: " line)) lines)
      (format stream "~&; file: ~a:~d" *source* line)
      (when (string/= (first lines) "")
        (terpri stream)))
    (format stream "~{~a~^~%~}" lines)))

(defun definition-p (form)
  "True for a form whose evaluation compiles code but runs none of it."
  (and (consp form) (member (first form) '(defun defmacro defmethod))))

(defun evaluate (form)
  "EVAL, with the YAML location in compiler messages about a definition."
  (if (definition-p form)
      (let ((buffer (make-string-output-stream))
            (stream *error-output*))
        (unwind-protect (let ((*error-output* buffer))
                          (eval form))
          (print-messages buffer *form-line* stream)))
      (eval form)))

(defun load-yaml (path)
  "Like CL:LOAD, for a YAML source file."
  (let* ((*load-pathname* (merge-pathnames path))
         (*load-truename* (truename path))
         (*source* (namestring path))
         (*package* *package*)
         (*readtable* *readtable*))
    (call-with-top-level-forms
     #'evaluate (uiop:read-file-string path :external-format :utf-8))
    t))

;;; COMPILE-FILE only takes a file of Lisp text. Give it a stub in which each
;;; top-level form is `#.(next-unit)`, on the same line as in the YAML. The
;;; compiler reads one form, processes it, then reads the next, so IN-PACKAGE,
;;; DEFMACRO and EVAL-WHEN affect later forms exactly as in a Lisp file.

(defvar *units* '())
(defvar *yaml-path* nil)
(defvar *messages* nil)
(defvar *message-stream* nil)

(defun next-unit ()
  ;; What the compiler has said by now is about the previous form.
  (when *form-line*
    (print-messages *messages* *form-line* *message-stream*))
  (setf *form-line* (car (first *units*)))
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
    (when *compile-verbose*
      (format t "~&; compiling file ~s~%" (namestring *yaml-path*)))
    (uiop:with-temporary-file (:pathname stub :type "lisp")
      (write-stub *units* stub)
      (with-compilation-unit (#+sbcl :source-namestring
                              #+sbcl (namestring *yaml-path*))
        (let ((*form-line* nil)
              (*messages* (make-string-output-stream))
              (*message-stream* *error-output*))
          (unwind-protect (let ((*error-output* *messages*))
                            (compile-file stub :output-file output-file
                                               :verbose nil))
            (print-messages *messages* *form-line* *message-stream*)))))))
