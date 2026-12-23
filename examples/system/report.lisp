(defpackage :shapes-report
  (:use :cl :shapes)
  (:export #:report))
(in-package :shapes-report)

(defun report ()
  (format nil "~,2f" (total-area (make-instance 'circle :radius 1)
                                 (list (make-instance 'square :side 2)))))
