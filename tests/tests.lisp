(defpackage :yamlisp-tests
  (:use :cl :fiveam :yamlisp))
(in-package :yamlisp-tests)

(def-suite :yamlisp)
(in-suite :yamlisp)

(defun yaml (&rest lines)
  (format nil "~{~a~%~}" lines))

(defun forms (&rest lines)
  (let ((*package* (find-package :yamlisp-tests)))
    (read-forms (apply #'yaml lines))))

(defun form (&rest lines)
  (first (apply #'forms lines)))

(defmacro reads (expected &rest lines)
  `(is (equalp ',expected (form ,@lines))))

(defun failure (&rest lines)
  "The error report from reading LINES, or NIL if they read."
  (handler-case (progn (apply #'forms lines) nil)
    (yamlisp-error (e) (princ-to-string e))))

(defmacro fails (expected &rest lines)
  `(let ((report (failure ,@lines)))
     (is (and report (search ,expected report))
         "expected an error containing ~s, got ~s" ,expected report)))

(defun example (name)
  (asdf:system-relative-pathname "yamlisp" (concatenate 'string "examples/" name)))

(defmacro with-yaml-file ((path &rest lines) &body body)
  `(uiop:with-temporary-file (:pathname ,path :stream out :type "yaml")
     (write-string (yaml ,@lines) out)
     :close-stream
     ,@body))

(test atoms
  (reads (a 1 2.5 1/2 -3 "s" "7" :k) "- [a, 1, 2.5, 1/2, -3, 's', \"7\", \\:k]")
  (reads (null true no nil nil) "- [null, true, no, ~, nil]")
  (reads (nil) "- [[]]")
  (reads (f nil x) "- - f" "  -" "  - x"))

(test escaped-indicators
  (reads (*x* >= #'car #\a - &key) "- [\\*x*, \\>=, \\#'car, \\#\\a, \\-, \\&key]")
  (reads (- * / + < = /= 1+) "- [-, \\*, /, +, <, =, /=, 1+]")
  (reads (#(1 2) |Foo Bar|) "- - \\#(1 2)" "  - \\|Foo Bar|")
  (reads (quote x) "- \\'x"))

(test strings
  (is (equal (list (format nil "a~%b") (format nil "one~%two~%") "x" "y")
             (form "- - \"a\\nb\"" "  - |" "    one" "    two" "  - ! x" "  - !!str y")))
  (is (equal (list (format nil "a~ab" (code-char 0))) (form "- [\"a\\0b\"]")))
  (is (equal '("λ é") (form "- ['λ é']"))))

(test calls
  (reads (f a b) "- f: [a, b]")
  (reads (f a) "- f: a")
  (reads (f) "- f:")
  (reads ((f)) "- [{f}]")
  (reads (f nil) "- f: ~")
  (reads (f (g x)) "- f: {g: x}")
  (reads (defun f (x) (g x)) "- defun f:" "    - [x]" "    - g: x")
  (reads (loop for x in xs collect (f x)) "- loop for x in xs collect: {f: x}"))

(test mappings-splice
  (reads (f x :a 1 :b (g 2)) "- f:" "    - x" "    - :a: 1" "      :b: {g: 2}")
  (reads (f :a (1 2)) "- f: {\\:a: [1, 2]}")
  (reads (let ((x 1) (y (g 2))) z) "- let:" "    - - x: 1" "        y: {g: 2}" "    - z")
  (reads (cond ((< n 1) a) (t b)) "- cond:" "    [<, n, 1]: a" "    t: b"))

(test lambda-lists
  (reads (a &optional b &key (c 1) &rest d) "- [a, &optional, b, &key, [c, 1], &rest, d]")
  (reads (&body body) "- - &body" "  - body")
  (fails "must be its own item" "- [&rest args]"))

(test dotted-lists
  (reads (a . b) "- [a, ., b]")
  (reads (a b . c) "- a: [b, ., c]")
  (fails "a dot must come" "- [., b]")
  (fails "a dot must come" "- [a, ., b, c]"))

(test tags
  (reads ('(a b) #'f '(g x) (1 . 2)) "- [!quote [a, b], !function f, !quote {g: x}, !lisp '(1 . 2)']")
  (fails "unknown tag !nope" "- !nope x"))

(test aliases-repeat-a-form
  (reads (list (f x) (f x)) "- list: [&call {f: x}, *call]")
  (fails "undefined alias *x; write \\*x" "- *x")
  (fails "undefined alias" "- &a [b, *a]"))

(test top-level
  (is (equal '((f 1) (g 2) h (i)) (forms "f: 1" "g: 2" "---" "- h" "- i:")))
  (is (equal '() (forms "# nothing"))))

(test lisp-syntax-is-not-a-comment
  (fails "<string>:1:3: YAML reads #'car as a comment; write \\#'car" "- #'car")
  (fails "reads #\\a" "- f: #\\a")
  (fails "reads #'car" "- !quote #'car")
  (fails "<string>:2:3: YAML reads #:x" "- [f," "  #:x" "  ]")
  (fails "reads #xFF" "- [f, #xFF" "  ]")
  (fails "reads #'b" "- a #'b")
  (is (equal '(nil a (f nil) b)
             (forms "- # note" "- a # note" "#'whole line" "- f: [ # note" "    ~] #bad"
                    "- b"))))

(test errors-have-positions
  (fails "<string>:2:7: YAML syntax" "- a" "- *foo*")
  (fails "leading backslash" "- [:key, 1]")
  (fails "leading backslash" "- \\a" "- >=: [1, 2]")
  (fails "<string>:2:1: duplicate mapping key \"f\"" "f: 1" "f: 2")
  (fails "list cannot be written inside a scalar" "- (+ 1 2)")
  (fails "expected one form" "- f: a b")
  (fails "<string>:1:6: cannot read" "- f: nopackage:x")
  (fails "top level" ":key: 1"))

(test quasiquote
  (flet ((evaluate (&rest lines)
           (let ((*package* (find-package :yamlisp-tests)))
             (eval (apply #'form lines)))))
    (is (equal '(a 3 1 2 z)
               (evaluate "- let:" "    - [[x, 3], [ys, {list: [1, 2]}]]"
                    "    - !quasi [a, !unquote x, !splice ys, z]")))
    (is (equal '(a . 3) (evaluate "- let: [[[x, 3]], !quasi [a, ., !unquote x]]")))
    ;; An inner quasi keeps its unquotes until it is evaluated itself.
    (is (equal '(a 3)
               (eval (evaluate "- let: [[[x, 3]], !quasi {quasi: [[a, !unquote {unquote: x}]]}]"))))))

(test load-evaluates-forms-in-order
  (with-yaml-file (path "- defpackage: [\\:yl-load, [\\:use, \\:cl]]"
                        "- in-package: \\:yl-load"
                        "- defvar: [\\*here*, \\*load-truename*]"
                        "- defun answer: [[], 42]")
    (let ((package *package*))
      (load-yaml path)
      (is (eq package *package*))
      (is (= 42 (uiop:symbol-call :yl-load :answer)))
      (is (equal (truename path)
                 (symbol-value (find-symbol "*HERE*" :yl-load)))))))

(defun messages (function)
  "What FUNCTION prints about a file with a bad call on line 4, and its name."
  (with-yaml-file (path "- in-package: :yamlisp-tests" "" "- defun fine: [[], 1]"
                        "- defun bad-call:" "    - []" "    - car: [1, 2]")
    (values (with-output-to-string (*error-output*)
              (let ((*standard-output* (make-broadcast-stream)))
                (funcall function path)))
            (namestring path))))

(test compiler-messages-name-the-yaml-line
  (dolist (function (list #'load-yaml #'compile-yaml-file))
    (multiple-value-bind (text path) (messages function)
      (is (search (format nil "; file: ~a:4~%; in: DEFUN BAD-CALL" path) text)
          "no YAML location in:~%~a" text)
      (is (not (search ".lisp" text))))))

(defun find-symbol-function (name package)
  (symbol-function (find-symbol name package)))

(test compile-to-fasl
  (with-yaml-file (path "- defpackage: [\\:yl-compile, [\\:use, \\:cl]]"
                        "- in-package: \\:yl-compile"
                        "- defmacro twice: [[x], !quasi {list: [!unquote x, !unquote x]}]"
                        "- defmacro source-type: [[], {pathname-type: \\*compile-file-truename*}]"
                        "- defun answer: [[], {twice: 21}]"
                        "- defun kind: [[], {source-type}]")
    (uiop:with-temporary-file (:pathname fasl :type "fasl")
      (multiple-value-bind (output warnings-p failure-p)
          (compile-yaml-file path :output-file fasl)
        (is (not warnings-p))
        (is (not failure-p))
        (load output)
        (is (compiled-function-p (find-symbol-function "ANSWER" :yl-compile)))
        (is (equal '(21 21) (uiop:symbol-call :yl-compile :answer)))
        (is (equal "yaml" (uiop:symbol-call :yl-compile :kind)))))))

(test asdf-system-shared-with-lisp
  (asdf:load-asd (example "system/shapes.asd"))
  (asdf:load-system "shapes")
  (is (equal "7.14" (uiop:symbol-call :shapes-report :report)))
  (signals error (uiop:symbol-call :shapes :area 1)))

(defun output-of (name)
  (let ((*package* (find-package :yamlisp-user))
        (*print-pretty* nil))
    (with-output-to-string (*standard-output*)
      (load-yaml (example name)))))

(test examples
  (let ((basics (output-of "basics.yaml")))
    (is (search "10! = 3628800" basics))
    (is (search ":ZERO :ODD" basics))
    (is (search "Howdy, world!" basics))
    (is (search "(1 4 9 16 25) sums to 55" basics))
    (is (search "(1 2 3)" basics)))
  (let ((macros (output-of "macros.yaml")))
    (is (search (format nil "3~%2~%1~%countdown took ") macros))
    (is (search "(LOOP (UNLESS X (RETURN)) (F X))" macros))))

(defmacro prints (example &rest expected)
  `(let ((output (output-of ,example)))
     ,@(loop for text in expected
             collect `(is (search ,text output) "expected ~s in:~%~a" ,text output))))

(test library-examples
  (prints "libraries/logs.yaml" "\"path\": \"/missing\"" "statuses: (200 404 200)")
  (prints "libraries/web.yaml"
          "<h1 class='greeting'>Hello, &lt;YAML&gt;</h1>" "<li>yaml</li><li>lisp</li>")
  (prints "libraries/database.yaml" "WHERE (year < ?)" "((\"ML\" 1973) (\"Lisp\" 1958))")
  (prints "libraries/parser.yaml" "1+2*3 = 7" "2*(3+4)-5 = 9" "10/4 = 5/2")
  (prints "libraries/patterns.yaml"
          "(+ (* A 1) 0) => A" "=> (/ B C)" "(- (F X) (F X)) => 0")
  (prints "libraries/threads.yaml" "9592 primes below 100000" "future: 42"))
