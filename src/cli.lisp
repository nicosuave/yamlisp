;;;; Command line.

(in-package :yamlisp)

(defvar *args* '()
  "Command-line arguments after the program file.")

(defparameter *usage* "Usage:
  yamlisp FILE [ARG...]     run a YAML program (- reads standard input)
  yamlisp -e YAML           evaluate YAML and print the result
  yamlisp --expand FILE     print the program as ordinary Lisp
")

(defun slurp (file)
  (if (string= file "-")
      (uiop:slurp-stream-string *standard-input*)
      (uiop:read-file-string file :external-format :utf-8)))

(defun defines-symbols-p (form)
  "True for a form that must run before later symbols can be read."
  (and (consp form)
       (symbolp (first form))
       (member (symbol-name (first form))
               '("DEFPACKAGE" "IN-PACKAGE" "QUICKLOAD" "LOAD-SYSTEM" "REQUIRE")
               :test #'string=)))

(defun expand (text)
  (let ((*print-case* :downcase)
        (*print-right-margin* 80))
    (call-with-top-level-forms
     (lambda (form)
       (when (defines-symbols-p form)
         (let ((*standard-output* (make-broadcast-stream)))
           (eval form)))
       (format t "~&~s~%" form))
     text)))

(defun run-command (arguments)
  (let ((command (first arguments))
        (*package* (find-package :yamlisp-user)))
    (cond ((or (null command) (member command '("-h" "--help") :test #'string=))
           (write-string *usage*))
          ((and (string= command "-e") (second arguments))
           (setf *source* "-e")
           (format t "~&~{~s~%~}"
                   (multiple-value-list
                    (call-with-top-level-forms #'evaluate (second arguments)))))
          ((and (string= command "--expand") (second arguments))
           (setf *source* (second arguments))
           (expand (slurp (second arguments))))
          ((and (string/= command "-") (uiop:string-prefix-p "-" command))
           (format *error-output* "~a" *usage*)
           (uiop:quit 2))
          (t
           (setf *args* (rest arguments))
           (if (string= command "-")
               (call-with-top-level-forms #'evaluate (slurp "-"))
               (load-yaml command))))))

(defun report-and-quit (condition hook)
  (declare (ignore hook))
  (finish-output)
  (if (typep condition 'yamlisp-error)
      (format *error-output* "~&~a~%" condition)
      (format *error-output* "~&~a:~@[~d:~] ~a~%" *source* *form-line* condition))
  (finish-output *error-output*)
  (uiop:quit 1))

(defun command-line ()
  ;; Some SBCL builds leave their own options in *POSIX-ARGV*, others remove them.
  (rest (or (member "--end-toplevel-options" sb-ext:*posix-argv* :test #'string=)
            sb-ext:*posix-argv*)))

(defun main (&optional (arguments (command-line)))
  ;; Runs only for conditions the program leaves unhandled.
  (setf sb-ext:*invoke-debugger-hook* #'report-and-quit)
  (run-command arguments)
  (finish-output)
  (uiop:quit 0))
