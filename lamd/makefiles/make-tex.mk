# Percentage lengths as fractions of the text block, for \includegraphics.
# 100% becomes 1.00\textwidth, 80% 0.80, 7% 0.07 and 33.3% 0.333. The first rule
# takes three or more digits, the next two, the last one. Kept to one basic
# regular expression script per variable so that BSD and GNU sed both accept it.
PERCENT_WIDTHS=s/width=\([0-9][0-9]*\)\([0-9][0-9]\)\.*\([0-9]*\)%/width=\1.\2\3\\textwidth/g;s/width=\([0-9][0-9]\)\.*\([0-9]*\)%/width=0.\1\2\\textwidth/g;s/width=\([0-9]\)\.*\([0-9]*\)%/width=0.0\1\2\\textwidth/g
PERCENT_HEIGHTS=s/height=\([0-9][0-9]*\)\([0-9][0-9]\)\.*\([0-9]*\)%/height=\1.\2\3\\textheight/g;s/height=\([0-9][0-9]\)\.*\([0-9]*\)%/height=0.\1\2\\textheight/g;s/height=\([0-9]\)\.*\([0-9]*\)%/height=0.0\1\2\\textheight/g

%.notes.tex.markdown: %.md ${DEPS}
	${PP} $< -o $@ --format notes --to tex --code sparse --snippets-path ${SNIPPETSDIR} --macros-path=$(MACROSDIR) --diagrams-dir ${DIAGRAMSDIR} --edit-links ${PPFLAGS} 
	# Fix percentage width for latex.
	sed -i -e '${PERCENT_WIDTHS}' $@
	sed -i -e '${PERCENT_HEIGHTS}' $@


# Exercise sheets (CIP-0013): no forced bibliography / bibtex.
ifeq ($(TEX_TEMPLATE),exercise)

${BASE}.notes.pdf: ${BASE}.notes.aux ${BASE}.notes.tex
	pdflatex -interaction=nonstopmode -shell-escape ${BASE}.notes.tex
	mkdir -p ${NOTESDIR}
	cp ${BASE}.notes.pdf ${NOTESDIR}/${OUT}.notes.pdf

${BASE}.notes.aux: ${BASE}.notes.tex
	pdflatex -interaction=nonstopmode -shell-escape ${BASE}.notes.tex

${BASE}.notes.tex: ${BASE}.notes.tex.markdown 
	pandoc  -s \
		--template ${NOTES_TEX_TEMPLATE} \
		--number-sections \
		-B ${INCLUDESDIR}/${NOTATION} \
		-o ${BASE}.notes.tex  \
		${BASE}.notes.tex.markdown 

else

${BASE}.notes.pdf: ${BASE}.notes.aux ${BASE}.notes.bbl ${BASE}.notes.tex
	pdflatex -interaction=nonstopmode -shell-escape ${BASE}.notes.tex
	mkdir -p ${NOTESDIR}
	cp ${BASE}.notes.pdf ${NOTESDIR}/${OUT}.notes.pdf

${BASE}.notes.bbl: ${BASE}.notes.aux ${BIBDEPS}
	bibtex ${BASE}.notes

${BASE}.notes.aux: ${BASE}.notes.tex
	pdflatex -interaction=nonstopmode -shell-escape ${BASE}.notes.tex

${BASE}.notes.tex: ${BASE}.notes.tex.markdown 
	pandoc  -s \
		--template ${NOTES_TEX_TEMPLATE} \
		--number-sections \
		--natbib \
		${BIBFLAGS} \
		-B ${INCLUDESDIR}/${NOTATION} \
		-o ${BASE}.notes.tex  \
		${BASE}.notes.tex.markdown 

endif

${BASE}.include.tex: ${BASE}.notes.tex.markdown ${TEXDEPS}
	pandoc  -s \
		--template ${TEMPLATESDIR}/pandoc/pandoc-include-tex-template.tex \
		--number-sections \
		--natbib \
		${BIBFLAGS} \
		-B ${INCLUDESDIR}/${NOTATION} \
		-o ${BASE}.include.tex  \
		${BASE}.notes.tex.markdown 
	cp ${BASE}.include.tex ${TEXDIR}/${BASE}.include.tex
	${SCRIPTDIR}/copy_web_diagrams.sh ${VERBOSE:+--verbose} ${BASE}.md texdiagrams ${TEXDIR}/diagrams ${SLIDESDIR} ${DIAGRAMSDIR} ${SNIPPETSDIR}

${BASE}.tex: ${BASE}.tex.markdown
	pandoc --template ${TEMPLATESDIR}/pandoc/pandoc-jekyll-tex-template ${PDSFLAGS} \
	       --markdown-headings=atx \
	       ${TEXFLAGS} \
               --to latex \
               --out ${BASE}.tex  ${BASE}.tex.markdown 
	${SCRIPTDIR}/copy_web_diagrams.sh ${VERBOSE:+--verbose} ${BASE}.md texdiagrams ${TEXDIR}/diagrams ${SLIDESDIR} ${DIAGRAMSDIR} ${SNIPPETSDIR}

# CIP-0017: Beamer slides PDF (pandoc -t beamer --slide-level 2).
%.slides.tex.markdown: %.md ${DEPS}
	${PP} $< -o $@ --format slides --to tex --code none --snippets-path ${SNIPPETSDIR} --macros-path=$(MACROSDIR) --diagrams-dir ${DIAGRAMSDIR} ${PPFLAGS}
	sed -i -e '${PERCENT_WIDTHS}' $@
	sed -i -e '${PERCENT_HEIGHTS}' $@

${BASE}.slides.tex: ${BASE}.slides.tex.markdown ${TEXDEPS}
	pandoc -s -t beamer --slide-level 2 \
		${CITEFLAGS} \
		--lua-filter ${INCLUDESDIR}/drop-leading-definitions.lua \
		-B ${INCLUDESDIR}/beamer-definitions-begin.tex \
		-B ${INCLUDESDIR}/${NOTATION} \
		-B ${INCLUDESDIR}/beamer-definitions-end.tex \
		-o ${BASE}.slides.tex \
		${BASE}.slides.tex.markdown
	${SCRIPTDIR}/copy_web_diagrams.sh ${VERBOSE:+--verbose} ${BASE}.md texdiagrams ${SLIDESDIR}/diagrams ${SLIDESDIR} ${DIAGRAMSDIR} ${SNIPPETSDIR}

${BASE}.slides.pdf: ${BASE}.slides.tex
	pdflatex -interaction=nonstopmode -shell-escape ${BASE}.slides.tex
	pdflatex -interaction=nonstopmode -shell-escape ${BASE}.slides.tex
	mkdir -p ${SLIDESDIR}
	cp ${BASE}.slides.pdf ${SLIDESDIR}/${OUT}.slides.pdf
