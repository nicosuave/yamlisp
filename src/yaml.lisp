;;;; YAML text -> node tree, using libyaml's event parser.
;;;;
;;;; Nodes keep what a normal YAML loader throws away and a Lisp needs: whether
;;;; a scalar was quoted, its tag, its anchor, mapping order, and its position.

(in-package :yamlisp)

(defvar *source* "<string>"
  "Name of the YAML source being read, for error messages.")

(define-condition yamlisp-error (error)
  ((source :initarg :source :reader error-source)
   (line :initarg :line :reader error-line)
   (column :initarg :column :reader error-column)
   (message :initarg :message :reader error-message))
  (:report (lambda (c stream)
             (format stream "~a:~d:~d: ~a" (error-source c) (error-line c)
                     (error-column c) (error-message c)))))

(defstruct node
  kind                                  ; :scalar, :sequence or :mapping
  value                                 ; string, list of nodes, or alist of nodes
  plain-p                               ; true for an unquoted scalar
  tag
  anchor
  (line 1)
  (column 1))

(defun fail (node control &rest arguments)
  (error 'yamlisp-error :source *source*
                        :line (node-line node)
                        :column (node-column node)
                        :message (apply #'format nil control arguments)))

;;; Events

(defun syntax-hint (problem)
  (if (some (lambda (text) (search text problem))
            '("alphabetic or numeric" "comment or line break" "node content"
              "cannot start any token"))
      " (a symbol that starts with a YAML indicator needs a leading backslash, as in \\*name*, \\>= or \\:key)"
      ""))

(defun event-properties (type data)
  "The slots of DATA, a pointer to scalar-shaped event data, as a plist."
  (flet ((slot (name) (cffi:foreign-slot-value data '(:struct scalar) name)))
    (append
     (when (member type '(:alias :scalar :sequence-start :mapping-start))
       (list :anchor (slot 'anchor)))
     (when (member type '(:scalar :sequence-start :mapping-start))
       (list :tag (slot 'tag)))
     (when (member type '(:sequence-start :mapping-start))
       (list :flow-p (eq (cffi:foreign-slot-value data '(:struct collection) 'style)
                         :flow)))
     (when (eq type :scalar)
       ;; Uses the length, so an embedded NUL does not cut the text short.
       (list :text (cffi:foreign-string-to-lisp (slot 'value)
                                                :count (slot 'length)
                                                :encoding :utf-8)
             :plain-p (eq (slot 'style) :plain))))))

(defun next-event (parser)
  "Return the next event as (type line column . properties)."
  (cffi:with-foreign-object (event '(:struct event))
    (when (zerop (yaml-parser-parse parser event))
      (multiple-value-bind (line column)
          (mark-position parser '(:struct parser-head) 'problem-mark)
        (let ((problem (or (cffi:foreign-slot-value parser '(:struct parser-head)
                                                    'problem)
                           "invalid YAML")))
          (error 'yamlisp-error
                 :source *source* :line line :column column
                 :message (format nil "YAML syntax: ~a~a" problem
                                  (syntax-hint problem))))))
    (unwind-protect
         (let ((type (cffi:foreign-slot-value event '(:struct event) 'type)))
           (multiple-value-bind (line column)
               (mark-position event '(:struct event) 'start-mark)
             (list* type line column
                    :start (mark-index event '(:struct event) 'start-mark)
                    :end (mark-index event '(:struct event) 'end-mark)
                    (event-properties
                     type
                     (cffi:foreign-slot-pointer event '(:struct event) 'data)))))
      (yaml-event-delete event))))

;;; Comments
;;;
;;; YAML reads `- #'car` as an empty item and a comment, which would silently
;;; turn a function into NIL. Such a comment is an error unless it has a line of
;;; its own, outside [] and {}.

(defun lisp-syntax-p (text start)
  "True if the # at START begins Lisp syntax such as #'car, #\\a or #xFF."
  (flet ((at (offset)
           (if (< (+ start offset) (length text))
               (char text (+ start offset))
               #\Space)))
    (or (find (at 1) "'\\:(.+|")
        (and (char-equal (at 1) #\p) (char= (at 2) #\"))
        (and (char-equal (at 1) #\c) (char= (at 2) #\())
        (let ((radix (case (char-downcase (at 1)) (#\x 16) (#\o 8) (#\b 2))))
          (and radix
               (digit-char-p (at 2) radix)
               (loop for offset from 2
                     for char = (at offset)
                     while (alphanumericp char)
                     always (digit-char-p char radix)))))))

(defun check-comments (text start end flow-p)
  "Signal an error if TEXT from START to END has a comment that looks like Lisp."
  (loop for hash = (position #\# text :start start :end end)
        while hash
        do (let ((line-start (1+ (or (position #\Newline text :end hash :from-end t)
                                     -1))))
             (when (and (lisp-syntax-p text hash)
                        (or flow-p
                            (find-if-not (lambda (c) (find c '(#\Space #\Tab))) text
                                         :start line-start :end hash)))
               (let ((token (subseq text hash
                                    (position-if (lambda (c) (find c '(#\Space #\Tab #\Return #\Newline #\, #\] #\})))
                                                 text :start hash))))
                 (fail (make-node :line (1+ (count #\Newline text :end hash))
                                  :column (1+ (- hash line-start)))
                       "YAML reads ~a as a comment; write \\~a, or put a space after the # of a comment"
                       token token)))
             (setf start (or (position #\Newline text :start hash :end end) end)))))

;;; Tree building

(defun node-identity (node)
  "A value that is EQUAL for two keys YAML considers the same."
  (list (node-kind node) (node-tag node) (node-plain-p node)
        (and (equal (node-value node) "") (node-anchor node))
        (ecase (node-kind node)
          (:scalar (node-value node))
          (:sequence (mapcar #'node-identity (node-value node)))
          (:mapping (loop for (k . v) in (node-value node)
                          collect (cons (node-identity k) (node-identity v)))))))

(defun check-unique-keys (pairs)
  (let ((seen (make-hash-table :test 'equal)))
    (loop for (key) in pairs
          for id = (node-identity key)
          do (when (gethash id seen)
               (fail key "duplicate mapping key~@[ ~s~]; YAML keys must be unique, so use a sequence of forms"
                     (and (eq (node-kind key) :scalar) (node-value key))))
             (setf (gethash id seen) t))))

(defun parse-yaml (text)
  "Parse TEXT and return the root node of each YAML document in it."
  (call-with-parser
   (lambda (parser)
     (let ((anchors (make-hash-table :test 'equal))
           (position 0)
           (open-collections '()))      ; true for each one written with [] or {}
       (labels
           ((next ()
              (let ((event (next-event parser)))
                (destructuring-bind (type line column &key start end flow-p
                                     &allow-other-keys)
                    event
                  (declare (ignore line column))
                  ;; Only indicators, white space and comments lie between events.
                  (when (< position start)
                    (check-comments text position start (first open-collections)))
                  (setf position (max position end))
                  (case type
                    ((:sequence-start :mapping-start) (push flow-p open-collections))
                    ((:sequence-end :mapping-end) (pop open-collections))))
                event))
            (build (event)
              (destructuring-bind (type line column &key anchor tag text plain-p
                                   &allow-other-keys)
                  event
                (if (eq type :alias)
                    (or (gethash anchor anchors)
                        (fail (make-node :line line :column column)
                              "undefined alias *~a; write \\*~a for a symbol that starts with *"
                              anchor anchor))
                    (let ((node (make-node :tag tag :anchor anchor
                                           :line line :column column)))
                      (ecase type
                        (:scalar
                         (setf (node-kind node) :scalar
                               (node-value node) text
                               (node-plain-p node) plain-p))
                        (:sequence-start
                         (setf (node-kind node) :sequence
                               (node-value node)
                               (loop for e = (next)
                                     until (eq (first e) :sequence-end)
                                     collect (build e))))
                        (:mapping-start
                         (setf (node-kind node) :mapping
                               (node-value node)
                               (loop for e = (next)
                                     until (eq (first e) :mapping-end)
                                     collect (let ((key (build e)))
                                               (cons key (build (next))))))
                         (check-unique-keys (node-value node))))
                      ;; Registered only once complete, so a node cannot
                      ;; contain itself.
                      (when anchor (setf (gethash anchor anchors) node))
                      node)))))
         (loop for event = (next)
               for type = (first event)
               until (eq type :stream-end)
               when (eq type :document-start)
                 do (clrhash anchors)
                 and collect (build (next))))))
   text))
