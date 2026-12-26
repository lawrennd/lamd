%.paper.tex.markdown: %.md ${DEPS}
	${PP} $< -o $@ --format notes --to tex --snippets-path ${SNIPPETSDIR} --macros-path=$(MACROSDIR) --code none ${PPFLAGS} 
	# Fix percentage width for latex (rules in make-tex.mk).
	sed -i -e '${PERCENT_WIDTHS}' $@
	sed -i -e '${PERCENT_HEIGHTS}' $@

${BASE}.paper.pdf: ${BASE}.paper.aux ${BASE}.paper.bbl ${BASE}.paper.tex
	pdflatex -shell-escape ${BASE}.paper.tex
	cp ${BASE}.paper.pdf ${NOTESDIR}/${OUT}.paper.pdf

${BASE}.paper.bbl: ${BASE}.paper.aux ${BIBDEPS}
	bibtex ${BASE}.notes

${BASE}.paper.aux: ${BASE}.paper.tex
	pdflatex -shell-escape ${BASE}.paper.tex


${BASE}.paper.tex: ${BASE}.paper.tex.markdown 
	pandoc  -s \
		--template ${TEMPLATESDIR}/pandoc/pandoc-notes-tex-template.tex \
		--number-sections \
		--natbib \
		${BIBFLAGS} \
		-B ${INCLUDESDIR}/${NOTATION} \
		-o ${BASE}.paper.tex  \
		${BASE}.paper.tex.markdown 
