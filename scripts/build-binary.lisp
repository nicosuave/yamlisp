;;;; Loaded by build-binary.sh to save yamlisp as an executable.

(require :asdf)

;;; SBCL's own modules are separate files that a machine without SBCL lacks, and
;;; many libraries need them, so they go in the executable.
(defvar *contribs*
  '("sb-bsd-sockets" "sb-cltl2" "sb-concurrency" "sb-introspect" "sb-md5"
    "sb-posix" "sb-rotate-byte" #-win32 "sb-sprof"))
(mapc #'require *contribs*)

(asdf:initialize-source-registry
 `(:source-registry
   (:directory ,(uiop:getenv "YAMLISP_ROOT"))
   (:tree ,(concatenate 'string (uiop:getenv "QUICKLISP_HOME")
                        "/dists/quicklisp/software/"))
   :ignore-inherited-configuration))
(asdf:load-system "yamlisp")

(in-package :yamlisp)

(defun load-libyaml ()
  (let ((bundled (merge-pathnames #+darwin "lib/libyaml.dylib"
                                  #+win32 "lib/libyaml.dll"
                                  #-(or darwin win32) "lib/libyaml.so"
                                  (truename sb-ext:*runtime-pathname*))))
    (cffi:load-foreign-library
     (if (probe-file bundled) bundled 'libyaml))))

(defun load-quicklisp ()
  (let* ((home (uiop:getenv "QUICKLISP_HOME"))
         (setup (merge-pathnames
                 "setup.lisp"
                 (if (and home (string/= home ""))
                     (uiop:ensure-directory-pathname home)
                     (merge-pathnames "quicklisp/" (user-homedir-pathname))))))
    (when (probe-file setup)
      (load setup))))

(defun start ()
  (setf sb-ext:*invoke-debugger-hook* #'report-and-quit)
  (uiop:call-image-restore-hook)
  (load-libyaml)
  (load-quicklisp)
  (main))

(defun save (path)
  (dolist (module cl-user::*contribs*)
    (asdf:register-preloaded-system module))
  ;; Their source is not on the user's machine, so ASDF must not look for it.
  (dolist (system (asdf:already-loaded-systems))
    (asdf:register-immutable-system system))
  (asdf:clear-configuration)
  (cffi:close-foreign-library 'libyaml)
  (uiop:call-image-dump-hook)
  (sb-ext:save-lisp-and-die path :executable t
                                 :toplevel #'start
                                 :save-runtime-options t))
