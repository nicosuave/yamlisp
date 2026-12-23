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

;;; libyaml access

(defun event-position (event)
  (let ((mark (cffi:foreign-slot-pointer event '(:struct libyaml.event:event-t)
                                         'libyaml.event:start-mark)))
    (values (1+ (libyaml.basic:mark-line mark))
            (1+ (libyaml.basic:mark-column mark)))))

(defun scalar-text (event)
  "The scalar's text. Uses the length, so an embedded NUL does not cut it short."
  (let* ((type '(:struct libyaml.event::scalar-t))
         (scalar (libyaml.event::scalar-pointer event)))
    (cffi:foreign-string-to-lisp
     (cffi:mem-ref (cffi:foreign-slot-pointer scalar type 'libyaml.event::value)
                   :pointer)
     :count (cffi:foreign-slot-value scalar type 'libyaml.event::length)
     :encoding :utf-8)))

(defun syntax-hint (problem)
  (if (some (lambda (text) (search text problem))
            '("alphabetic or numeric" "comment or line break" "node content"
              "cannot start any token"))
      " (a symbol that starts with a YAML indicator needs a leading backslash, as in \\*name*, \\>= or \\:key)"
      ""))

(defun next-event (parser)
  "Return the next event as (type line column . data)."
  (libyaml.macros:with-event (event)
    ;; libyaml only clears the event once it starts parsing, and WITH-EVENT
    ;; always deletes it, so it must not hold garbage.
    (dotimes (i (cffi:foreign-type-size '(:struct libyaml.event:event-t)))
      (setf (cffi:mem-aref event :unsigned-char i) 0))
    (unless (libyaml.parser:parse parser event)
      (let ((mark (cffi:foreign-slot-pointer
                   parser '(:struct libyaml.parser:parser-t)
                   'libyaml.parser::problem-mark))
            (problem (or (libyaml.parser:error-message parser) "invalid YAML")))
        (error 'yamlisp-error
               :source *source*
               :line (1+ (libyaml.basic:mark-line mark))
               :column (1+ (libyaml.basic:mark-column mark))
               :message (format nil "YAML syntax: ~a~a" problem
                                (syntax-hint problem)))))
    (let ((type (libyaml.event:event-type event)))
      (multiple-value-bind (line column) (event-position event)
        (list* type line column
               (case type
                 (:alias-event (libyaml.event:event-alias-data event))
                 (:scalar-event
                  (list* :text (scalar-text event)
                         (libyaml.event:event-scalar-data event)))
                 (:sequence-start-event
                  (libyaml.event:event-sequence-start-data event))
                 (:mapping-start-event
                  (libyaml.event:event-mapping-start-data event))))))))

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
  (libyaml.macros:with-parser (parser text)
    (let ((anchors (make-hash-table :test 'equal)))
      (labels
          ((next () (next-event parser))
           (build (event)
             (destructuring-bind (type line column &key anchor tag text style
                                  &allow-other-keys)
                 event
               (if (eq type :alias-event)
                   (or (gethash anchor anchors)
                       (fail (make-node :line line :column column)
                             "undefined alias *~a; write \\*~a for a symbol that starts with *"
                             anchor anchor))
                   (let ((node (make-node :tag tag :anchor anchor
                                          :line line :column column)))
                     (ecase type
                       (:scalar-event
                        (setf (node-kind node) :scalar
                              (node-value node) text
                              (node-plain-p node) (eq style :plain-scalar-style)))
                       (:sequence-start-event
                        (setf (node-kind node) :sequence
                              (node-value node)
                              (loop for e = (next)
                                    until (eq (first e) :sequence-end-event)
                                    collect (build e))))
                       (:mapping-start-event
                        (setf (node-kind node) :mapping
                              (node-value node)
                              (loop for e = (next)
                                    until (eq (first e) :mapping-end-event)
                                    collect (let ((key (build e)))
                                              (cons key (build (next))))))
                        (check-unique-keys (node-value node))))
                     ;; Registered only once complete, so a node cannot
                     ;; contain itself.
                     (when anchor (setf (gethash anchor anchors) node))
                     node)))))
        (loop for event = (next)
              for type = (first event)
              until (eq type :stream-end-event)
              when (eq type :document-start-event)
                do (clrhash anchors)
                and collect (build (next)))))))
