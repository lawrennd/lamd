;;; lamd-mode.el --- Major mode for LaMD talks and snippets -*- lexical-binding: t; -*-

;; Version: 0.1
;; Package-Requires: ((emacs "28.1") (markdown-mode "2.5"))
;; Keywords: languages, outlines, hypermedia
;; URL: https://github.com/lawrennd/lamd

;;; Commentary:

;; `markdown-mode' plus LaMD: the gpp macros are highlighted, \include
;; files are links, and \section, \newslide, \notes{...} and friends
;; can be folded and moved.  Files on disk are plain LaMD throughout.
;;
;; Setup:
;;
;;   (require 'lamd-mode)
;;
;; Markdown files that contain LaMD commands then open in `lamd-mode'.
;; The snippets and macros directories come from the nearest _lamd.yml.
;; For files with no _lamd.yml (such as the snippets themselves) set
;; `lamd-snippets-dir' and `lamd-macros-dir'.
;;
;; Links
;;   click, C-c C-o   open the \include (creates it if you agree)
;;   M-.              go to the \include file, or a macro's definition
;;   M-,              go back
;; Structure
;;   TAB, S-TAB       fold the item at point / the whole file
;;   C-c up, down     move the item
;;   C-c left, right  promote / demote a section
;; Editing
;;   C-M-i            complete a \command or an \include path
;;   C-c C-v i        insert an \include
;;   C-c C-v s        insert a new slide
;;   C-c C-v l, n     wrap the region in \slides{...} / \notes{...}
;;   C-c C-v w        list the files that include this one
;;   C-c C-v m        build with maketalk
;; Everything else is as in `markdown-mode'.

;;; Code:

(require 'markdown-mode)
(require 'outline)
(require 'imenu)
(require 'xref)
(require 'grep)
(require 'flyspell)
(require 'seq)
(require 'subr-x)

(defgroup lamd nil "Editing LaMD talks and snippets." :group 'markdown)

(defcustom lamd-snippets-dir nil
  "Snippets directory, used when no _lamd.yml gives `snippetsdir'."
  :type '(choice (const nil) directory))

(defcustom lamd-macros-dir nil
  "Directory of LaMD .gpp files, used when no _lamd.yml gives `macrosdir'."
  :type '(choice (const nil) directory))

(defcustom lamd-search-dirs nil
  "Directories that `lamd-who-includes' searches.
If nil, search the snippets directory and a talks directory beside it."
  :type '(repeat directory))

(defcustom lamd-enable-math t
  "Whether to highlight LaTeX maths in LaMD buffers."
  :type 'boolean)

(defcustom lamd-code-language "python"
  "Language used to highlight \\code{...} blocks, or nil for a plain face."
  :type '(choice (const nil) string))

;;; Faces

(defface lamd-command-face '((t :inherit font-lock-function-name-face))
  "Face for general LaMD commands.")
(defface lamd-structure-face '((t :inherit font-lock-keyword-face))
  "Face for \\section, \\newslide and similar.")
(defface lamd-block-face '((t :inherit font-lock-type-face :weight bold))
  "Face for \\notes, \\slides and other audience blocks.")
(defface lamd-conditional-face '((t :inherit font-lock-preprocessor-face))
  "Face for \\define, \\ifdef and other gpp directives.")
(defface lamd-include-face '((t :inherit link))
  "Face for \\include paths.")
(defface lamd-missing-face '((t :inherit font-lock-warning-face :underline t))
  "Face for \\include paths that cannot be found.")
(defface lamd-slide-title-face '((t :inherit markdown-header-face-4))
  "Face for \\newslide titles.")

;;; Configuration lookup

(defvar-local lamd--inherited nil
  "Cons of (SNIPPETS . MACROS) from the buffer that linked here.")

(defvar lamd--config-cache (make-hash-table :test #'equal))
(defvar lamd--file-cache (make-hash-table :test #'equal))
(defvar lamd--macro-cache (make-hash-table :test #'equal))

(defun lamd--config-files ()
  "Return _lamd.yml files to consult: the nearest, then neighbours'."
  (let ((dir (locate-dominating-file default-directory "_lamd.yml")))
    (append (and dir (list (expand-file-name "_lamd.yml" dir)))
            (file-expand-wildcards
             (expand-file-name "../*/_lamd.yml" default-directory)))))

(defun lamd--read-config (key file)
  "Return directory KEY from the _lamd.yml FILE, or nil."
  (with-temp-buffer
    (insert-file-contents file)
    (when (re-search-forward
           (concat "^" key ":[ \t]*\\([^#\n]*[^# \t\n]\\)") nil t)
      (file-name-as-directory
       (expand-file-name
        (substitute-in-file-name
         (string-trim (match-string 1) "[\"' ]+" "[\"' ]+"))
        (file-name-directory file))))))

(defun lamd--config (key)
  "Return directory KEY from _lamd.yml, or nil."
  (let ((id (cons key default-directory)))
    (when (eq 'none (gethash id lamd--config-cache 'none))
      (puthash id
               (save-match-data
                 (seq-some (lambda (file) (lamd--read-config key file))
                           (lamd--config-files)))
               lamd--config-cache))
    (gethash id lamd--config-cache)))

(defun lamd-snippets-directory ()
  "Return the snippets directory for this buffer, or nil."
  (or (lamd--config "snippetsdir") (car lamd--inherited) lamd-snippets-dir
      ;; Inside the snippets repository itself, use its root.
      (when-let ((dir (and buffer-file-name
                           (locate-dominating-file default-directory "includes"))))
        (file-name-directory (directory-file-name (expand-file-name dir))))))

(defun lamd-macros-directory ()
  "Return the LaMD macros directory for this buffer, or nil."
  (or (lamd--config "macrosdir") (cdr lamd--inherited) lamd-macros-dir))

(defun lamd-locate (name)
  "Return the file that \\include{NAME} refers to, or nil.
Directories are searched in the order that LaMD gives gpp."
  (seq-some (lambda (dir)
              (when dir
                (let ((file (expand-file-name name dir)))
                  (and (file-regular-p file) file))))
            (list default-directory
                  (lamd-snippets-directory)
                  (lamd-macros-directory))))

(defun lamd-refresh ()
  "Forget cached settings, macros and file lists, and redo highlighting."
  (interactive)
  (mapc #'clrhash (list lamd--config-cache lamd--file-cache lamd--macro-cache))
  (font-lock-flush))

;;; Commands

(defconst lamd-levels
  '(("section" . 1) ("thanks" . 1) ("references" . 1)
    ("subsection" . 2) ("subsubsection" . 3)
    ("newslide" . 4)
    ("notes" . 5) ("slides" . 5) ("slidesincremental" . 5)
    ("speakernotes" . 5) ("include" . 5))
  "Outline level of each LaMD command.")

(defconst lamd--blocks
  '("notes" "slides" "slidesincremental" "speakernotes" "narration"
    "displaynotes" "comment"))

(defconst lamd--directives
  '("define" "defeval" "undef" "eval" "ifdef" "ifndef" "ifeq" "ifneq" "if"
    "else" "endif" "include"))

(defconst lamd--code-commands
  '("code" "setupcode" "helpercode" "displaycode" "plotcode" "setupplotcode"
    "setupdisplaycode" "setuphelpercode" "testcode" "setuptestcode"
    "loaddisplaycode" "showcode" "matlabcode" "installcode"))

(defconst lamd--common-commands
  '("figure" "includediagram" "includejpg" "includepng" "includesvg"
    "includegif" "includeimg" "includeyoutube" "columns" "aligncenter"
    "centerdiv" "div" "href" "reading" "addreading" "addblog" "setupplotcode"
    "writeassignment" "codeassignment" "includecovariance" "exercise" "loadcode" "diagramsDir" "writeDiagramsDir"
    "scriptsDir" "draw" "startanimation" "newframe" "endanimation")
  "Commands recognised even when the macros directory is not available.")

(defconst lamd-outline-regexp
  (concat "\\(?:\\\\" (regexp-opt (mapcar #'car lamd-levels) t)
          "\\_>\\|\\(##+\\) \\)"))

(defun lamd--macros ()
  "Return a hash table of LaMD macros: name to (ARGS FILE LINE)."
  (let ((dir (lamd-macros-directory)))
    (or (gethash dir lamd--macro-cache)
        (save-match-data
          (let ((table (make-hash-table :test #'equal)))
            (dolist (name (append (mapcar #'car lamd-levels) lamd--blocks
                                  lamd--directives lamd--code-commands
                                  lamd--common-commands))
              (puthash name nil table))
            (when (and dir (file-directory-p dir))
              (dolist (file (directory-files dir t "\\.gpp\\'"))
                (with-temp-buffer
                  (insert-file-contents file)
                  (while (re-search-forward
                          "\\\\def\\(?:ine\\|eval\\){\\\\\\([[:alpha:]]+\\)\\(\\(?:{[[:alnum:]]*}\\)*\\)}"
                          nil t)
                    (let ((name (match-string 1)) (args (match-string 2)))
                      ;; Prefer the definition that names its arguments.
                      (when (> (length args)
                               (or (length (car (gethash name table))) 0))
                        (puthash name (list args file (line-number-at-pos))
                                 table))
                      (unless (gethash name table)
                        (puthash name (list args file (line-number-at-pos))
                                 table)))))))
            (puthash dir table lamd--macro-cache))))))

(defun lamd--known-p (name)
  "Non-nil if NAME is a LaMD command."
  (not (eq 'no (gethash name (lamd--macros) 'no))))

(defun lamd--command-face (name)
  "Return the face for command NAME."
  (cond ((member name lamd--blocks) 'lamd-block-face)
        ((member name lamd--directives) 'lamd-conditional-face)
        ((assoc name lamd-levels) 'lamd-structure-face)
        (t 'lamd-command-face)))

(defun lamd--group-end (open limit)
  "Return the position after the brace group starting at OPEN, up to LIMIT.
Return nil if it does not close."
  (save-excursion
    (goto-char open)
    (let ((depth 0) (end nil))
      (while (and (not end)
                  (re-search-forward "\\\\[{}]\\|[{}]" limit t))
        (pcase (char-before)
          ((guard (eq (char-after (match-beginning 0)) ?\\)) nil)
          (?\{ (setq depth (1+ depth)))
          (?\} (setq depth (1- depth))
               (when (<= depth 0) (setq end (point))))))
      end)))

(defun lamd--in-comment-p (pos)
  "Non-nil if POS is in an HTML comment."
  (save-match-data (nth 4 (save-excursion (syntax-ppss pos)))))

;;; Code blocks

(defconst lamd--code-regexp
  (concat "\\\\" (regexp-opt lamd--code-commands) "{"))

(defun lamd--extend-over-code (start end)
  "Widen START and END to whole \\code{...} blocks.  Return a cons."
  (save-excursion
    (save-match-data
      (goto-char start)
      (end-of-line)
      (when (re-search-backward lamd--code-regexp nil t)
        (let ((close (lamd--group-end (1- (match-end 0)) nil)))
          (when (and close (> close start))
            (setq start (min start (line-beginning-position))
                  end (max end close)))))
      (goto-char end)
      (when (re-search-backward lamd--code-regexp start t)
        (setq end (max end (or (lamd--group-end (1- (match-end 0)) nil) end))))
      (cons start end))))

(defun lamd--syntax-extend (start end)
  "Extend START and END for `syntax-propertize-extend-region-functions'."
  (let ((new (lamd--extend-over-code start end)))
    (unless (equal new (cons start end)) new)))

(defvar font-lock-beg)
(defvar font-lock-end)
(defun lamd--font-lock-extend ()
  "Extend the font-lock region over whole code blocks."
  (let ((new (lamd--extend-over-code font-lock-beg font-lock-end)))
    (unless (and (= (car new) font-lock-beg) (= (cdr new) font-lock-end))
      (setq font-lock-beg (car new)
            font-lock-end (cdr new))
      t)))

(defun lamd--syntax-propertize (start end)
  "Propertize START to END as Markdown, but not inside \\code{...}.
Otherwise Python comments would be taken for headings."
  (markdown-syntax-propertize start end)
  (with-silent-modifications
    (save-excursion
      (goto-char start)
      (while (re-search-forward lamd--code-regexp end t)
        (when-let ((close (lamd--group-end (1- (point)) nil)))
          (remove-text-properties (point) (min end (1- close))
                                  markdown--syntax-properties)
          (goto-char (min end close)))))))

(defun lamd--prepare-code-buffer ()
  "Set up the hidden buffer that `markdown-mode' uses to highlight code.
Doing it here avoids the language's mode hooks, which may start servers."
  (let ((mode (markdown-get-lang-mode lamd-code-language)))
    (when (fboundp mode)
      (with-current-buffer
          (get-buffer-create
           (concat " markdown-code-fontification:" (symbol-name mode)))
        (unless (eq major-mode mode)
          (delay-mode-hooks (funcall mode)))))))

(defun lamd--fontify-code (limit)
  "Highlight the insides of \\code{...} blocks up to LIMIT."
  (while (re-search-forward lamd--code-regexp limit t)
    (let* ((beg (point))
           (close (lamd--group-end (1- beg) limit)))
      (when (and close (not (lamd--in-comment-p beg)))
        (let ((end (1- close)))
          (when (< beg end)
            (remove-text-properties
             beg end '(face nil invisible nil display nil composition nil))
            (when lamd-code-language
              (lamd--prepare-code-buffer)
              (markdown-fontify-code-block-natively
               lamd-code-language beg end))
            (font-lock-append-text-property beg end 'face 'markdown-code-face)
            ;; Jit-lock must refontify the block as a unit.
            (put-text-property beg end 'font-lock-multiline t)))
        (goto-char close))))
  nil)

;;; Highlighting

(defvar lamd-link-map
  (let ((map (make-sparse-keymap)))
    (define-key map [follow-link] 'mouse-face)
    (define-key map [mouse-2] #'lamd-mouse-follow)
    map)
  "Keymap on \\include paths.")

(defun lamd--include-properties ()
  "Return text properties for the \\include path just matched."
  (let* ((name (string-trim (match-string-no-properties 1)))
         (file (save-match-data (lamd-locate name))))
    ;; `markdown-url-face' stops Markdown reading _ in a path as italics.
    `(face (,(if file 'lamd-include-face 'lamd-missing-face) markdown-url-face)
           mouse-face highlight
           keymap ,lamd-link-map
           help-echo ,(if file (abbreviate-file-name file)
                        (concat name ": not found")))))

(defun lamd--match-include (limit)
  "Match the path of an \\include up to LIMIT."
  (let (found)
    (while (and (not found)
                (re-search-forward "\\\\include{\\([^}\n]+\\)}" limit t))
      (setq found (not (lamd--in-comment-p (match-beginning 0)))))
    found))

(defun lamd--match-asset (limit)
  "Match the path of a figure command, such as \\includediagram, up to LIMIT."
  (re-search-forward "\\\\include[a-z]+{\\([^{}\n]+\\)}" limit t))

(defun lamd--match-command (limit)
  "Match a known LaMD command up to LIMIT."
  (let (found)
    (while (and (not found)
                (re-search-forward "\\\\\\([[:alpha:]]+\\)" limit t))
      (setq found (and (lamd--known-p (match-string-no-properties 1))
                       (not (lamd--in-comment-p (match-beginning 0))))))
    found))

(defun lamd--match-title (limit)
  "Match a section or slide title up to LIMIT.
Group 1 is the command and group 2 the title."
  (let (found)
    (while (and (not found)
                (re-search-forward
                 "\\\\\\(\\(?:sub\\)*section\\|newslide\\){" limit t))
      (let* ((cmd (list (match-beginning 1) (match-end 1)))
             (beg (match-beginning 0))
             (open (point))
             (close (lamd--group-end (1- open) (line-end-position))))
        (when (and close (not (lamd--in-comment-p beg)))
          (set-match-data (append (list beg close) cmd (list open (1- close))))
          (setq found t))))
    found))

(defun lamd--title-face ()
  "Return the face for the title just matched."
  (pcase (match-string-no-properties 1)
    ("section" 'markdown-header-face-1)
    ("subsection" 'markdown-header-face-2)
    ("subsubsection" 'markdown-header-face-3)
    (_ 'lamd-slide-title-face)))

(defvar lamd-font-lock-keywords
  (append
   '((lamd--match-include (1 (lamd--include-properties) t))
     (lamd--match-asset (1 'markdown-url-face t)))
   markdown-mode-font-lock-keywords
   '((lamd--fontify-code)
     (lamd--match-title (2 (lamd--title-face) append))
     ;; A list may start straight after the brace: \slides{* First point
     ("\\\\[[:alpha:]]+{\\([*+-]\\) " (1 'markdown-list-face prepend))
     (lamd--match-command
      ;; Markdown marks the backslash as hideable markup; undo that.
      (0 (list 'face (lamd--command-face (match-string-no-properties 1))
               'invisible nil)
         t))))
  "Font-lock keywords for `lamd-mode'.")

;;; Following links

(defun lamd--include-at-point ()
  "Return the path in the \\include at point, or the only one on this line."
  (save-excursion
    (let ((pos (point)) (names nil) (here nil))
      (beginning-of-line)
      (while (re-search-forward "\\\\include{\\([^}\n]+\\)}"
                                (line-end-position) t)
        (let ((name (string-trim (match-string-no-properties 1))))
          (push name names)
          (when (<= (match-beginning 0) pos (match-end 0)) (setq here name))))
      (or here (and (null (cdr names)) (car names))))))

(defun lamd-open-include (name &optional other-window)
  "Open the \\include file NAME, in OTHER-WINDOW if non-nil.
If it does not exist, offer to create it in the snippets directory."
  (interactive (list (or (lamd--include-at-point)
                         (user-error "No \\include here"))
                     current-prefix-arg))
  (let ((file (lamd-locate name))
        (dirs (cons (lamd-snippets-directory) (lamd-macros-directory))))
    (unless file
      (setq file (expand-file-name name (or (car dirs) default-directory)))
      (unless (y-or-n-p (format "%s does not exist.  Create it? "
                                (abbreviate-file-name file)))
        (user-error "Cannot find %s" name)))
    (xref-push-marker-stack)
    (funcall (if other-window #'find-file-other-window #'find-file) file)
    (setq lamd--inherited dirs)
    (when (derived-mode-p 'markdown-mode)
      (unless (derived-mode-p 'lamd-mode) (lamd-mode))
      (setq lamd--inherited dirs)
      (font-lock-flush))))

(defun lamd-mouse-follow (event)
  "Open the \\include clicked on in EVENT."
  (interactive "e")
  (mouse-set-point event)
  (call-interactively #'lamd-open-include))

(defun lamd-follow-thing-at-point (arg)
  "Open the \\include at point, or else follow a Markdown link.
With ARG, use another window."
  (interactive "P")
  (let ((name (lamd--include-at-point)))
    (if (and name (not (markdown-link-p)))
        (lamd-open-include name arg)
      (markdown-follow-thing-at-point arg))))

(defun lamd--command-at-point ()
  "Return the name of the \\command at point, or nil."
  (save-excursion
    (skip-chars-backward "[:alpha:]")
    (when (eq (char-before) ?\\) (backward-char))
    (when (looking-at "\\\\\\([[:alpha:]]+\\)")
      (match-string-no-properties 1))))

(defun lamd--xref-backend ()
  "Use the LaMD xref backend when on an \\include or a known command."
  (let ((name (lamd--command-at-point)))
    (when (or (lamd--include-at-point) (and name (lamd--known-p name)))
      'lamd)))

(cl-defmethod xref-backend-identifier-at-point ((_backend (eql 'lamd)))
  "Return the \\include path or \\command at point."
  (let ((name (lamd--command-at-point)))
    (if (and name (not (equal name "include")) (lamd--known-p name))
        (concat "\\" name)
      (lamd--include-at-point))))

(cl-defmethod xref-backend-definitions ((_backend (eql 'lamd)) id)
  "Return the file or macro definition for ID."
  (if (string-prefix-p "\\" id)
      (pcase (gethash (substring id 1) (lamd--macros))
        (`(,args ,file ,line)
         (list (xref-make (concat id args)
                          (xref-make-file-location file line 0)))))
    (when-let ((file (lamd-locate id)))
      (list (xref-make id (xref-make-file-location file 1 0))))))

(cl-defmethod xref-backend-identifier-completion-table ((_backend (eql 'lamd)))
  "Complete over LaMD commands."
  (mapcar (lambda (name) (concat "\\" name)) (hash-table-keys (lamd--macros))))

(defun lamd-who-includes ()
  "List the talks and snippets that \\include this file."
  (interactive)
  (unless buffer-file-name (user-error "Buffer has no file"))
  (let* ((file (file-truename buffer-file-name))
         (snippets (lamd-snippets-directory))
         (root (and snippets (file-name-as-directory (file-truename snippets))))
         (name (if (and root (string-prefix-p root file))
                   (file-relative-name file root)
                 (file-name-nondirectory file)))
         (dirs (or lamd-search-dirs
                   (delq nil
                         (list root
                               (let ((talks (and root (expand-file-name
                                                       "../talks" root))))
                                 (and talks (file-directory-p talks) talks))))
                   (list default-directory))))
    (grep (format "grep -rnHF --include=\"*.md\" -e %s %s"
                  (shell-quote-argument name)
                  (mapconcat (lambda (dir)
                               (shell-quote-argument (expand-file-name dir)))
                             dirs " ")))))

;;; Completion and help

(defun lamd--snippet-files ()
  "Return the includable files, relative to the snippets directory."
  (when-let ((dir (lamd-snippets-directory)))
    (or (gethash dir lamd--file-cache)
        (puthash dir
                 (mapcar (lambda (file) (file-relative-name file dir))
                         (directory-files-recursively
                          dir "\\.md\\'" nil
                          (lambda (d) (not (string-prefix-p
                                            "." (file-name-nondirectory d))))))
                 lamd--file-cache))))

(defun lamd-completion-at-point ()
  "Complete an \\include path or a \\command."
  (cond
   ((looking-back "\\\\include{[ \t]*\\([^{}\n]*\\)" (line-beginning-position))
    (list (match-beginning 1)
          (save-excursion (skip-chars-forward "^{} \t\n") (point))
          (lamd--snippet-files) :exclusive 'no))
   ((looking-back "\\\\\\([[:alpha:]]*\\)" (line-beginning-position))
    (let ((macros (lamd--macros)))
      (list (match-beginning 1)
            (save-excursion (skip-chars-forward "[:alpha:]") (point))
            (hash-table-keys macros)
            :annotation-function (lambda (name) (car (gethash name macros)))
            :exclusive 'no)))))

(defun lamd-eldoc (&rest _)
  "Describe the \\include or \\command at point."
  (let* ((name (lamd--command-at-point))
         (args (and name (car (gethash name (lamd--macros))))))
    (cond ((and args (not (string-empty-p args))) (concat "\\" name args))
          ((lamd--include-at-point)
           (let ((file (lamd-locate (lamd--include-at-point))))
             (if file (abbreviate-file-name file) "Include file not found"))))))

;;; Structure

(defun lamd-outline-level ()
  "Return the outline level of the heading at point."
  (save-excursion
    (beginning-of-line)
    (cond ((not (looking-at lamd-outline-regexp)) 5)
          ((match-beginning 2) (min 4 (- (match-end 2) (match-beginning 2))))
          (t (cdr (assoc (match-string-no-properties 1) lamd-levels))))))

(defun lamd--on-item-p ()
  "Non-nil if this line starts a LaMD item."
  (save-excursion (beginning-of-line) (looking-at "\\\\[[:alpha:]]")
                  (looking-at lamd-outline-regexp)))

(defun lamd-cycle (&optional arg)
  "Fold or unfold the LaMD item at point, or else call `markdown-cycle'.
ARG is passed to `markdown-cycle'."
  (interactive "P")
  (if (and (lamd--on-item-p) (not arg))
      (outline-cycle)
    (markdown-cycle arg)))

(defun lamd-cycle-buffer ()
  "Cycle folding of the whole file; in a table, move back a cell."
  (interactive)
  (if (markdown-table-at-point-p)
      (call-interactively #'markdown-shifttab)
    (outline-cycle-buffer)))

;;; Safe moves

(defun lamd--balanced-p (beg end)
  "Non-nil if braces and HTML comments balance between BEG and END."
  (let ((depth 0) (comment nil) (ok t))
    (save-excursion
      (goto-char beg)
      (while (and ok (re-search-forward "\\\\[{}]\\|[{}]\\|<!--\\|-->" end t))
        (pcase (match-string 0)
          ("<!--" (if comment (setq ok nil) (setq comment t)))
          ("-->" (if comment (setq comment nil) (setq ok nil)))
          ((guard comment) nil)
          ("{" (setq depth (1+ depth)))
          ("}" (setq depth (1- depth))
           (when (< depth 0) (setq ok nil))))))
    (and ok (not comment) (= depth 0))))

(defun lamd--check-subtree ()
  "Signal an error unless the subtree at point is self-contained."
  (save-excursion
    (outline-back-to-heading t)
    (let ((beg (point)))
      (outline-end-of-subtree)
      (unless (lamd--balanced-p beg (point))
        (user-error "Item crosses a {...} block or comment; move it by hand")))))

(defun lamd--move (sibling-fn move-fn)
  "Move the subtree with MOVE-FN if it and its SIBLING-FN are self-contained."
  (lamd--check-subtree)
  (save-excursion
    (outline-back-to-heading t)
    (when (funcall sibling-fn) (lamd--check-subtree)))
  (save-excursion                       ; a subtree at EOF needs a newline
    (goto-char (point-max))
    (unless (bolp) (insert "\n")))
  (funcall move-fn 1))

(defun lamd-move-up ()
  "Move the LaMD item, list item or table row at point up."
  (interactive)
  (if (lamd--on-item-p)
      (lamd--move #'outline-get-last-sibling #'outline-move-subtree-up)
    (call-interactively #'markdown-move-up)))

(defun lamd-move-down ()
  "Move the LaMD item, list item or table row at point down."
  (interactive)
  (if (lamd--on-item-p)
      (lamd--move #'outline-get-next-sibling #'outline-move-subtree-down)
    (call-interactively #'markdown-move-down)))

;;; Promote and demote

(defun lamd--shift (from-to)
  "Rename section macros in the subtree at point using alist FROM-TO."
  (save-excursion
    (outline-back-to-heading t)
    (unless (looking-at "\\\\\\(?:sub\\)*section{")
      (user-error "Not on a section"))
    (let ((beg (point))
          (end (copy-marker (save-excursion (outline-end-of-subtree) (point))))
          (re "^\\\\\\(\\(?:sub\\)*section\\){"))
      (while (re-search-forward re end t)
        (unless (assoc (match-string 1) from-to)
          (user-error "Cannot shift \\%s any further" (match-string 1))))
      (goto-char beg)
      (while (re-search-forward re end t)
        (replace-match (cdr (assoc (match-string 1) from-to)) t t nil 1)))))

(defun lamd--on-section-p ()
  "Non-nil if this line starts a \\section, \\subsection and so on."
  (save-excursion (beginning-of-line) (looking-at "\\\\\\(?:sub\\)*section{")))

(defun lamd-promote ()
  "Promote the section at point and those under it, or a Markdown item."
  (interactive)
  (if (lamd--on-section-p)
      (lamd--shift '(("subsection" . "section")
                     ("subsubsection" . "subsection")))
    (call-interactively #'markdown-promote)))

(defun lamd-demote ()
  "Demote the section at point and those under it, or a Markdown item."
  (interactive)
  (if (lamd--on-section-p)
      (lamd--shift '(("section" . "subsection")
                     ("subsection" . "subsubsection")))
    (call-interactively #'markdown-demote)))

;;; Inserting

(defun lamd-insert-include (name)
  "Insert an \\include of the snippet NAME, with completion."
  (interactive (list (completing-read "Include: " (lamd--snippet-files))))
  (insert "\\include{" name "}"))

(defun lamd-insert-slide (title)
  "Insert a slide called TITLE and leave point in its \\slides block."
  (interactive "sSlide title: ")
  (unless (bolp) (insert "\n"))
  (insert "\\newslide{" title "}\n\n\\slides{* ")
  (save-excursion (insert "}\n\n\\notes{}\n")))

(defun lamd--wrap (command)
  "Wrap the region in COMMAND, or insert an empty one."
  (if (use-region-p)
      (let ((beg (region-beginning)) (end (copy-marker (region-end))))
        (goto-char end)
        (skip-chars-backward " \t\n" beg)
        (insert "}")
        (goto-char beg)
        (insert "\\" command "{"))
    (insert "\\" command "{")
    (save-excursion (insert "}"))))

(defun lamd-wrap-slides ()
  "Wrap the region in \\slides{...}."
  (interactive)
  (lamd--wrap "slides"))

(defun lamd-wrap-notes ()
  "Wrap the region in \\notes{...}."
  (interactive)
  (lamd--wrap "notes"))

(defun lamd-maketalk (format)
  "Build this talk with maketalk, as FORMAT or in every format."
  (interactive (list (completing-read "Format (default all): "
                                      '("all" "slides" "notes")
                                      nil t nil nil "all")))
  (unless buffer-file-name (user-error "Buffer has no file"))
  (save-buffer)
  (compile (concat "maketalk "
                   (shell-quote-argument
                    (file-name-nondirectory buffer-file-name))
                   (unless (equal format "all") (concat " --format " format)))))

;;; Mode

(defconst lamd--line-regexp
  (concat "[ \t]*\\\\"
          (regexp-opt '("include" "section" "subsection" "subsubsection"
                        "newslide" "thanks" "references" "define" "defeval"
                        "undef" "ifdef" "ifndef" "ifeq" "ifneq" "else"
                        "endif"))
          "\\_>")
  "Lines that filling must leave alone.")

(defun lamd--enclosing-commands ()
  "Return the names of commands whose {...} arguments contain this line."
  (save-excursion
    (beginning-of-line)
    (let ((depth 0) (names nil))
      (while (re-search-backward "[{}]" nil t)
        (cond
         ((eq (char-before) ?\\))      ; an escaped brace
         ((eq (char-after) ?\}) (setq depth (1+ depth)))
         ((> depth 0) (setq depth (1- depth)))
         ;; An open brace: either a command's first argument, or a later one,
         ;; in which case the scan goes on to pass over those before it.
         ((looking-back "\\\\\\([[:alpha:]]+\\)" (line-beginning-position))
          (push (match-string-no-properties 1) names))
         ((eq (char-before) ?\})
          (push (lamd--command-before (point)) names))))
      (delq nil names))))

(defun lamd--command-before (pos)
  "Return the command whose arguments, such as {a}{b}, end at POS."
  (save-excursion
    (goto-char pos)
    (let ((going t))
      (while (and going (eq (char-before) ?\}))
        (let ((depth 0) (open nil))
          (while (and (not open) (re-search-backward "[{}]" nil t))
            (unless (eq (char-before) ?\\)
              (setq depth (+ depth (if (eq (char-after) ?\}) 1 -1)))
              (when (= depth 0) (setq open t))))
          (setq going open)))
      (when (looking-back "\\\\\\([[:alpha:]]+\\)" (line-beginning-position))
        (match-string-no-properties 1)))))

(defun lamd--in-display-math-p ()
  "Non-nil if point is between $$ markers opened in this paragraph."
  (save-excursion
    (end-of-line 0)
    (let ((start (save-excursion
                   (if (re-search-backward "^[ \t]*$" nil t) (point) (point-min)))))
      (and (< start (point))
           (= 1 (% (how-many "\\$\\$" start (point)) 2))))))

(defun lamd--fill-barrier-p ()
  "Non-nil if the current line must not be filled."
  (save-excursion
    (beginning-of-line)
    (or (looking-at lamd--line-regexp)
        (looking-at "[ \t]*\\(?:}+[ \t]*\\)?$")
        (looking-at "[ \t]*\\\\\\(?:begin\\|end\\|\\[\\|\\]\\)")
        (looking-at "[ \t]*\\\\[[:alpha:]]+{[ \t]*$")
        (looking-at ".*\\$\\$")
        (and (looking-at "[ \t]*\\\\\\([[:alpha:]]+\\)")
             (let ((name (match-string-no-properties 1)))
               (and (lamd--known-p name)
                    (not (member name (cons "href" lamd--blocks))))))
        (let ((code (lamd--extend-over-code (point) (point))))
          (/= (car code) (cdr code)))
        (seq-difference (lamd--enclosing-commands) lamd--blocks)
        (lamd--in-display-math-p))))

(defun lamd--fill-paragraph (&optional justify)
  "Fill the text at point with JUSTIFY.
Code, display maths, figures and lines that are only a command are
left alone, and text is never joined to them."
  (unless (lamd--fill-barrier-p)
    (save-excursion
      (let ((block (concat "[ \t]*\\\\" (regexp-opt lamd--blocks) "{"))
            beg end)
        (setq end (copy-marker
                   (save-excursion
                     (forward-line 1)
                     (while (not (or (eobp) (looking-at block)
                                     (lamd--fill-barrier-p)))
                       (forward-line 1))
                     (point))))
        (setq beg (save-excursion
                    (beginning-of-line)
                    (while (not (or (bobp) (looking-at block)
                                    (save-excursion (forward-line -1)
                                                    (lamd--fill-barrier-p))))
                      (forward-line -1))
                    (point)))
        (save-restriction
          (narrow-to-region beg end)
          (markdown-fill-paragraph justify)))))
  t)

(defvar lamd-mode-map
  (let ((map (make-sparse-keymap)))
    (define-key map (kbd "TAB") #'lamd-cycle)
    (define-key map (kbd "<backtab>") #'lamd-cycle-buffer)
    (define-key map (kbd "C-c <up>") #'lamd-move-up)
    (define-key map (kbd "C-c <down>") #'lamd-move-down)
    (define-key map (kbd "C-c <left>") #'lamd-promote)
    (define-key map (kbd "C-c <right>") #'lamd-demote)
    (define-key map (kbd "C-M-i") #'completion-at-point)
    (define-key map (kbd "C-c C-o") #'lamd-follow-thing-at-point)
    (define-key map (kbd "C-c C-v i") #'lamd-insert-include)
    (define-key map (kbd "C-c C-v s") #'lamd-insert-slide)
    (define-key map (kbd "C-c C-v l") #'lamd-wrap-slides)
    (define-key map (kbd "C-c C-v n") #'lamd-wrap-notes)
    (define-key map (kbd "C-c C-v w") #'lamd-who-includes)
    (define-key map (kbd "C-c C-v m") #'lamd-maketalk)
    map)
  "Keymap for `lamd-mode'.")

(defvar lamd-flyspell-map
  (let ((map (make-sparse-keymap)))
    (set-keymap-parent map flyspell-mode-map)
    (define-key map (kbd "C-M-i") #'completion-at-point)
    map)
  "Flyspell's keys in `lamd-mode', with C-M-i left for completion.")

(defun lamd-flyspell-check-word-p ()
  "Return t if Flyspell should check the word just before point.
LaMD command names and code are skipped."
  (and (markdown-flyspell-check-word-p)
       (not (markdown--face-p (1- (point)) '(markdown-code-face)))
       (save-excursion
         (skip-chars-backward "^[:alpha:]")
         (skip-chars-backward "[:alpha:]")
         (not (eq (char-before) ?\\)))))

(easy-menu-define lamd-mode-menu lamd-mode-map "Menu for LaMD."
  '("LaMD"
    ["Open include" lamd-follow-thing-at-point]
    ["Who includes this file?" lamd-who-includes]
    "---"
    ["Insert include..." lamd-insert-include]
    ["Insert slide..." lamd-insert-slide]
    ["Wrap in \\slides" lamd-wrap-slides]
    ["Wrap in \\notes" lamd-wrap-notes]
    "---"
    ["Build talk..." lamd-maketalk]
    ["Refresh macros and links" lamd-refresh]))

;;;###autoload
(define-derived-mode lamd-mode markdown-mode "LaMD"
  "Major mode for LaMD: Markdown with gpp macros and \\include links."
  ;; Highlighting
  (setq font-lock-defaults
        (cons 'lamd-font-lock-keywords (cdr font-lock-defaults)))
  (setq-local markdown-enable-math lamd-enable-math)
  (setq-local syntax-propertize-function #'lamd--syntax-propertize)
  (add-hook 'syntax-propertize-extend-region-functions
            #'lamd--syntax-extend t t)
  (add-hook 'font-lock-extend-region-functions
            #'lamd--font-lock-extend t t)
  (syntax-ppss-flush-cache (point-min))
  ;; Structure
  (setq-local outline-regexp lamd-outline-regexp
              outline-level #'lamd-outline-level
              imenu-create-index-function #'imenu-default-create-index-function
              imenu-generic-expression
              '((nil "^\\\\\\(?:sub\\)*section{\\([^}\n]+\\)" 1)
                ("Slides" "^\\\\newslide{\\([^}\n]+\\)" 1)
                ("Includes" "^\\\\include{\\([^}\n]+\\)" 1)))
  ;; Filling
  (setq-local fill-paragraph-function #'lamd--fill-paragraph
              paragraph-start (concat lamd--line-regexp "\\|\\\\"
                                      (regexp-opt lamd--blocks) "{\\|"
                                      paragraph-start)
              paragraph-separate (concat lamd--line-regexp "\\|"
                                         paragraph-separate))
  ;; Spelling
  (setq-local flyspell-generic-check-word-predicate
              #'lamd-flyspell-check-word-p)
  (push (cons 'flyspell-mode lamd-flyspell-map)
        minor-mode-overriding-map-alist)
  ;; Links, completion and help
  (add-hook 'xref-backend-functions #'lamd--xref-backend nil t)
  (add-hook 'completion-at-point-functions #'lamd-completion-at-point nil t)
  (add-hook 'eldoc-documentation-functions #'lamd-eldoc nil t))

;;;###autoload
(defun lamd-file-p ()
  "Non-nil if this buffer visits a Markdown file that uses LaMD commands."
  (and buffer-file-name
       (string-match-p "\\.\\(?:md\\|markdown\\)\\'" buffer-file-name)
       (save-excursion
         (goto-char (point-min))
         (re-search-forward
          "^\\\\\\(?:include\\|section\\|subsection\\|newslide\\|notes\\|slides\\|ifndef\\){"
          nil t))))

;;;###autoload
(add-to-list 'magic-mode-alist '(lamd-file-p . lamd-mode))

(provide 'lamd-mode)
;;; lamd-mode.el ends here
