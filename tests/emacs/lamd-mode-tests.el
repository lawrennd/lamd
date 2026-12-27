;;; lamd-mode-tests.el --- Tests for lamd-mode -*- lexical-binding: t; -*-

;;; Commentary:

;; Run from the repository root, with markdown-mode installed as a package:
;;
;;   emacs --batch -f package-initialize -L emacs \
;;     -l tests/emacs/lamd-mode-tests.el -f ert-run-tests-batch-and-exit

;;; Code:

(require 'ert)
(require 'lamd-mode)

(defvar python-mode-hook)

(defmacro lamd-tests-with (text &rest body)
  "Run BODY in a fontified `lamd-mode' buffer holding TEXT.
The buffer sits in a scratch talks directory beside a snippets directory
that contains _ai/includes/a_b_c.md."
  (declare (indent 1))
  `(let* ((root (file-name-as-directory (make-temp-file "lamd" t)))
          (default-directory (concat root "talks/_ai/"))
          (lamd-snippets-dir nil)
          (lamd-macros-dir (expand-file-name
                            "lamd/macros/" lamd-tests-repository)))
     (unwind-protect
         (progn
           (make-directory default-directory t)
           (make-directory (concat root "snippets/_ai/includes") t)
           (write-region "x" nil (concat root "snippets/_ai/includes/a_b_c.md")
                         nil 'quiet)
           (write-region "snippetsdir: ../../snippets/\n" nil "_lamd.yml"
                         nil 'quiet)
           (lamd-refresh)
           (with-temp-buffer
             (insert ,text)
             (lamd-mode)
             (font-lock-ensure)
             (goto-char (point-min))
             ,@body))
       (delete-directory root t))))

(defconst lamd-tests-repository
  (expand-file-name "../../" (file-name-directory
                              (or load-file-name buffer-file-name)))
  "Root of the lamd repository.")

(defun lamd-tests-face (string)
  "Return the faces at the first occurrence of STRING, as a list."
  (goto-char (point-min))
  (search-forward string)
  (ensure-list (get-text-property (match-beginning 0) 'face)))

(ert-deftest lamd-test-highlighting ()
  (lamd-tests-with "\\section{Title}\n\n\\notes{Some *text*}\n\n$\\frac{a}{b}$\n"
    (should (memq 'lamd-structure-face (lamd-tests-face "\\section")))
    (should (memq 'markdown-header-face-1 (lamd-tests-face "Title")))
    (should (memq 'lamd-block-face (lamd-tests-face "\\notes")))
    (should (memq 'markdown-italic-face (lamd-tests-face "text")))
    (should-not (memq 'lamd-command-face (lamd-tests-face "\\frac")))))

(ert-deftest lamd-test-code-comments-are-not-headings ()
  (lamd-tests-with "\\code{x = 1\n# comment\ny = 2}\n\n# Heading\n"
    (should (memq 'markdown-code-face (lamd-tests-face "# comment")))
    (should-not (memq 'markdown-header-face-1 (lamd-tests-face "comment")))
    (should (memq 'markdown-header-face-1 (lamd-tests-face "Heading")))))

(ert-deftest lamd-test-include-links ()
  (lamd-tests-with "\\include{_ai/includes/a_b_c.md}\n\\include{_ai/nope.md}\n"
    (should (memq 'lamd-include-face (lamd-tests-face "_ai/includes")))
    (should-not (memq 'markdown-italic-face (lamd-tests-face "b_c")))
    (should (memq 'lamd-missing-face (lamd-tests-face "_ai/nope")))
    (goto-char (point-min))
    (should (equal (lamd-locate (lamd--include-at-point))
                   (concat root "snippets/_ai/includes/a_b_c.md")))))

(ert-deftest lamd-test-macro-definition ()
  (lamd-tests-with "\\newslide{A}\n"
    (forward-char 3)
    (should (eq (xref-find-backend) 'lamd))
    (should (xref-backend-definitions
             'lamd (xref-backend-identifier-at-point 'lamd)))))

(ert-deftest lamd-test-completion ()
  (lamd-tests-with "\\include{_ai/inc"
    (goto-char (point-max))
    (completion-at-point)
    (should (equal (buffer-string) "\\include{_ai/includes/a_b_c.md"))))

(ert-deftest lamd-test-completion-key ()
  (lamd-tests-with ""
    (should (eq (key-binding (kbd "C-M-i")) 'completion-at-point))
    (setq-local flyspell-mode t)
    (should (eq (key-binding (kbd "C-M-i")) 'completion-at-point))
    (should (eq (key-binding (kbd "C-c $"))
                'flyspell-correct-word-before-point))))

(ert-deftest lamd-test-flyspell-skips-commands ()
  (lamd-tests-with "\\newslide{Title}\n\nword\n"
    (search-forward "newslide")
    (should-not (lamd-flyspell-check-word-p))
    (search-forward "Title")
    (should (lamd-flyspell-check-word-p))
    (search-forward "word")
    (should (lamd-flyspell-check-word-p))))

(ert-deftest lamd-test-code-does-not-run-python-hooks ()
  (when (get-buffer " markdown-code-fontification:python-mode")
    (kill-buffer " markdown-code-fontification:python-mode"))
  (let* ((ran nil)
         (python-mode-hook (list (lambda () (setq ran t)))))
    (lamd-tests-with "\\code{def f(): pass}\n"
      (should-not ran)
      (should (memq 'font-lock-keyword-face (lamd-tests-face "def"))))))

(ert-deftest lamd-test-move-round-trip ()
  (let ((text "\\section{A}\n\n\\notes{a\n\nb}\n\n\\section{B}\n\nb\n"))
    (lamd-tests-with text
      (lamd-move-down)
      (should (string-prefix-p "\\section{B}" (buffer-string)))
      (lamd-move-up)
      (should (equal (buffer-substring-no-properties 1 (point-max)) text)))))

(ert-deftest lamd-test-move-refuses-to-split-a-block ()
  (lamd-tests-with "\\slides{a\n\\newslide{A}\nb}\n\\newslide{B}\n"
    (forward-line 1)
    (should-error (lamd-move-down) :type 'user-error)))

(ert-deftest lamd-test-demote ()
  (lamd-tests-with "\\section{A}\n\\subsection{B}\n\\section{C}\n"
    (lamd-demote)
    (should (equal (buffer-substring-no-properties 1 (point-max))
                   "\\subsection{A}\n\\subsubsection{B}\n\\section{C}\n"))))

(ert-deftest lamd-test-fill-keeps-commands-and-code ()
  (let ((text "\\include{a.md}\n\\include{b.md}\n\\code{x = 1\ny = 2}\n"))
    (lamd-tests-with text
      (while (not (eobp))
        (fill-paragraph)
        (forward-line 1))
      (should (equal (buffer-substring-no-properties 1 (point-max)) text)))))

(provide 'lamd-mode-tests)
;;; lamd-mode-tests.el ends here
