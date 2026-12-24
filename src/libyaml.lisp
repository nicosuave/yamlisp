;;;; The part of libyaml's C interface that yamlisp needs.
;;;;
;;;; The cl-libyaml system declares size_t as unsigned long, which is too small
;;;; on 64-bit Windows, so these definitions are separate from it.

(in-package :yamlisp)

(cffi:define-foreign-library libyaml
  (:darwin (:or "libyaml.dylib" "libyaml-0.2.dylib"
                "/opt/homebrew/lib/libyaml.dylib" "/usr/local/lib/libyaml.dylib"))
  (:windows (:or "libyaml.dll" "libyaml-0-2.dll" "yaml.dll"))
  (t (:or "libyaml-0.so.2" "libyaml.so")))

(cffi:use-foreign-library libyaml)

(cffi:defctype size-t #+64-bit :uint64 #-64-bit :uint32)

(cffi:defcenum event-type
  :none
  :stream-start :stream-end
  :document-start :document-end
  :alias :scalar
  :sequence-start :sequence-end
  :mapping-start :mapping-end)

(cffi:defcenum scalar-style
  :any :plain :single-quoted :double-quoted :literal :folded)

(cffi:defcstruct mark
  (index size-t)
  (line size-t)
  (column size-t))

(cffi:defcenum collection-style
  :any :block :flow)

;;; An alias event holds only the first of these slots.
(cffi:defcstruct scalar
  (anchor :string)
  (tag :string)
  (value :pointer)
  (length size-t)
  (plain-implicit :int)
  (quoted-implicit :int)
  (style scalar-style))

;;; Sequence and mapping events have the same layout.
(cffi:defcstruct collection
  (anchor :string)
  (tag :string)
  (implicit :int)
  (style collection-style))

(cffi:defcstruct event
  (type event-type)
  (data (:struct scalar))               ; the largest member of a C union
  (start-mark (:struct mark))
  (end-mark (:struct mark)))

(cffi:defcstruct parser-head
  "The public first slots of yaml_parser_t."
  (error :int)
  (problem :string)
  (problem-offset size-t)
  (problem-value :int)
  (problem-mark (:struct mark)))

(defconstant +parser-size+ 1024
  "More than the size of yaml_parser_t, which is about 500 bytes.")

(cffi:defcfun "yaml_parser_initialize" :int (parser :pointer))
(cffi:defcfun "yaml_parser_delete" :void (parser :pointer))
(cffi:defcfun "yaml_parser_set_input_string" :void
  (parser :pointer) (input :pointer) (size size-t))
(cffi:defcfun "yaml_parser_parse" :int (parser :pointer) (event :pointer))
(cffi:defcfun "yaml_event_delete" :void (event :pointer))

(defun mark-index (pointer type slot)
  "The zero-based character offset of the mark in SLOT."
  (cffi:foreign-slot-value (cffi:foreign-slot-pointer pointer type slot)
                           '(:struct mark) 'index))

(defun mark-position (pointer type slot)
  "The one-based line and column of the mark in SLOT."
  (let ((mark (cffi:foreign-slot-pointer pointer type slot)))
    (cffi:with-foreign-slots ((line column) mark (:struct mark))
      (values (1+ line) (1+ column)))))

(defun call-with-parser (function text)
  (cffi:with-foreign-string ((input size) text :encoding :utf-8
                                               :null-terminated-p nil)
    (cffi:with-foreign-object (parser :uint8 +parser-size+)
      (when (zerop (yaml-parser-initialize parser))
        (error "libyaml could not create a parser"))
      (unwind-protect
           (progn
             (yaml-parser-set-input-string parser input size)
             (funcall function parser))
        (yaml-parser-delete parser)))))
