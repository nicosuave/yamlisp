;;;; Node tree -> Lisp forms.

(in-package :yamlisp)

;;; Atoms

(defparameter *indicators* "-?:,[]{}#&*!|>'\"%@`"
  "Characters YAML treats specially at the start of a plain scalar.")

(defvar *atom-readtable* nil)

(defun make-atom-readtable ()
  "The current readtable, minus lists: structure belongs in the YAML."
  (let ((table (copy-readtable)))
    (set-macro-character
     #\( (lambda (stream char)
           (declare (ignore stream char))
           (error "a list cannot be written inside a scalar; use a YAML sequence, or !lisp \"(...)\""))
     nil table)
    table))

(defun unescape (text)
  "Drop a leading backslash that protects a YAML indicator."
  (if (and (> (length text) 1)
           (char= (char text 0) #\\)
           (find (char text 1) *indicators*))
      (subseq text 1)
      text))

(defun first-paragraph (condition)
  "CONDITION's report without the stream details SBCL appends to it."
  (let ((text (princ-to-string condition)))
    (string-trim '(#\Space #\Newline)
                 (subseq text 0 (search (format nil "~%~%") text)))))

(defun quicklisp-hint (condition)
  (if (and (typep condition 'package-error)
           (equal (package-error-package condition) "QL"))
      " Quicklisp was not found in ~/quicklisp or $QUICKLISP_HOME."
      ""))

(defun read-all (text node)
  "Read every form in TEXT with the Lisp reader."
  (handler-case
      (with-input-from-string (stream text)
        (loop with eof = '#:eof
              for form = (read stream nil eof)
              until (eq form eof)
              collect form))
    (error (e)
      (fail node "cannot read ~s: ~a~a" text (first-paragraph e)
            (quicklisp-hint e)))))

(defun read-atoms (node)
  (let ((*readtable* (or *atom-readtable* (make-atom-readtable))))
    (read-all (unescape (node-value node)) node)))

(defun read-one (forms node)
  (if (= (length forms) 1)
      (first forms)
      (fail node "expected one form in ~s but found ~d; quote it for a string, or use a sequence"
            (node-value node) (length forms))))

;;; Structure

(defconstant +dot+ '+dot+
  "Stands for a plain `.` until the list around it is assembled.")

(defun bare-p (node kind)
  (and (eq (node-kind node) kind) (null (node-tag node))))

(defun plain-p (node)
  (and (bare-p node :scalar) (node-plain-p node)))

(defun empty-p (node)
  (and (plain-p node) (null (node-anchor node)) (string= (node-value node) "")))

(defun lambda-list-keyword-p (name)
  (member (concatenate 'string "&" name) lambda-list-keywords
          :test #'string-equal))

(defun check-anchor (node)
  ;; `[&rest args]` is an anchor on ARGS, which would silently drop &REST.
  (let ((anchor (node-anchor node)))
    (when (and anchor
               (lambda-list-keyword-p anchor)
               (not (and (plain-p node) (string= (node-value node) ""))))
      (fail node "&~a must be its own item, as in [&~a, name]" anchor anchor))))

(defun assemble (elements node)
  "Turn ELEMENTS into a list, honouring a dot before the last one."
  (let ((dot (position +dot+ elements)))
    (cond ((null dot) elements)
          ((and (plusp dot) (= dot (- (length elements) 2)))
           (append (subseq elements 0 dot) (first (last elements))))
          (t (fail node "a dot must come between list items, before the last one")))))

(defun pair-elements (key value)
  "The elements the mapping pair KEY: VALUE adds to the list around it."
  (let ((heads (if (and (plain-p key) (not (equal (node-value key) "")))
                   (read-atoms key)
                   (list (node-form key)))))
    (cond ((or (null heads) (empty-p key))
           (fail key "a mapping key cannot be empty"))
          ((and (null (rest heads)) (keywordp (first heads)))
           (list (first heads) (node-form value)))
          (t
           (list (assemble (append heads (node-elements value)) key))))))

(defun node-elements (node)
  "The elements NODE contributes when its contents join a surrounding list."
  (check-anchor node)
  (cond ((empty-p node) '())
        ((bare-p node :sequence)
         (loop for item in (node-value node)
               append (cond ((bare-p item :mapping) (node-elements item))
                            ((and (plain-p item) (string= (node-value item) "."))
                             (list +dot+))
                            (t (list (node-form item))))))
        ((bare-p node :mapping)
         (loop for (key . value) in (node-value node)
               append (pair-elements key value)))
        (t (list (node-form node)))))

(defun tagged-form (node)
  (let ((tag (node-tag node))
        (bare (copy-node node)))
    (setf (node-tag bare) nil)
    (flet ((tag-p (name) (string= tag name))
           (scalar-text ()
             (unless (eq (node-kind node) :scalar)
               (fail node "~a needs a scalar" tag))
             (node-value node)))
      (cond ((tag-p "!quote") (list 'quote (node-form bare)))
            ((tag-p "!function") (list 'function (node-form bare)))
            ((tag-p "!quasi") (list 'quasi (node-form bare)))
            ((tag-p "!unquote") (list 'unquote (node-form bare)))
            ((tag-p "!splice") (list 'splice (node-form bare)))
            ((tag-p "!lisp") (read-one (read-all (scalar-text) node) node))
            ((or (tag-p "!") (tag-p "tag:yaml.org,2002:str")) (scalar-text))
            (t (fail node "unknown tag ~a" tag))))))

(defun node-form (node)
  "The single Lisp form NODE stands for."
  (check-anchor node)
  (cond ((node-tag node) (tagged-form node))
        ((eq (node-kind node) :sequence) (assemble (node-elements node) node))
        ((eq (node-kind node) :mapping)
         (let ((elements (node-elements node)))
           (unless (= (length elements) 1)
             (fail node "this mapping makes ~d elements where one form is needed; put it in a sequence"
                   (length elements)))
           (first elements)))
        ((not (node-plain-p node)) (node-value node))
        ((string= (node-value node) "")
         ;; YAML reads `&optional` as an anchor on an empty node.
         (when (node-anchor node)
           (first (read-all (concatenate 'string "&" (node-anchor node)) node))))
        ((string= (node-value node) "~") nil)
        (t (read-one (read-atoms node) node))))

;;; Top level

(defun top-level-units (text)
  "Split TEXT into top-level forms, as a list of (line . thunk).
Each thunk reads its form when called, so that earlier forms can first be
evaluated and define the packages and readtables it needs."
  (let ((source *source*))
    (flet ((unit (node elements)
             (cons (node-line node)
                   (lambda ()
                     (let* ((*source* source)
                            (*atom-readtable* (make-atom-readtable))
                            (forms (funcall elements)))
                       (unless (and (= (length forms) 1)
                                    (not (eq (first forms) +dot+)))
                         (fail node "a keyword argument or dot cannot stand at top level"))
                       (first forms))))))
      (flet ((pair-units (mapping)
               (loop for pair in (node-value mapping)
                     collect (let ((pair pair))
                               (unit (car pair)
                                     (lambda ()
                                       (pair-elements (car pair) (cdr pair))))))))
        (loop for root in (parse-yaml text)
              append (cond ((empty-p root) '())
                           ((bare-p root :mapping) (pair-units root))
                           ((bare-p root :sequence)
                            (loop for item in (node-value root)
                                  append (if (bare-p item :mapping)
                                             (pair-units item)
                                             (let ((item item))
                                               (list (unit item
                                                           (lambda ()
                                                             (list (node-form item)))))))))
                           (t (let ((root root))
                                (list (unit root
                                            (lambda ()
                                              (list (node-form root)))))))))))))

(defun read-forms (text)
  "Read every top-level form in the YAML string TEXT, without evaluating any."
  (loop for (nil . thunk) in (top-level-units text)
        collect (funcall thunk)))

;;; Quasiquotation, written with the !quasi, !unquote and !splice tags

(defun expand-quasi (form depth)
  (cond ((atom form) (list 'quote form))
        ((eq (first form) 'unquote)
         (if (= depth 1)
             (second form)
             `(list 'unquote ,(expand-quasi (second form) (1- depth)))))
        ((eq (first form) 'quasi)
         `(list 'quasi ,(expand-quasi (second form) (1+ depth))))
        ((and (consp (first form)) (eq (first (first form)) 'splice))
         (let ((spliced (second (first form)))
               (tail (expand-quasi (rest form) depth)))
           (if (= depth 1)
               `(append ,spliced ,tail)
               `(cons (list 'splice ,(expand-quasi spliced (1- depth))) ,tail))))
        (t `(cons ,(expand-quasi (first form) depth)
                  ,(expand-quasi (rest form) depth)))))

(defmacro quasi (form)
  "Backquote for YAML: UNQUOTE and SPLICE inside FORM play the part of , and ,@."
  (expand-quasi form 1))
