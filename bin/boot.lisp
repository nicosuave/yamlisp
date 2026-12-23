;;;; Loaded by bin/yamlisp: finds Quicklisp and loads yamlisp.

(require :asdf)

(let ((setup (merge-pathnames
              "setup.lisp"
              (let ((home (uiop:getenv "QUICKLISP_HOME")))
                (if (and home (string/= home ""))
                    (uiop:ensure-directory-pathname home)
                    (merge-pathnames "quicklisp/" (user-homedir-pathname)))))))
  (when (probe-file setup)
    (load setup)))

(push (uiop:pathname-parent-directory-pathname
       (uiop:pathname-directory-pathname *load-truename*))
      asdf:*central-registry*)

(let ((*standard-output* (make-broadcast-stream)))
  (if (find-package :ql)
      (uiop:symbol-call :ql :quickload "yamlisp" :silent t)
      (asdf:load-system "yamlisp")))
