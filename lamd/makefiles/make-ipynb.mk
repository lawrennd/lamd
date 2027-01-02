# Jupyter notebook generation using pandoc (notedown dependency removed)
# mdpp --to ipynb resolves \diagramsDir as a web URL from _lamd.yml (diagramsurl /
# url+baseurl+diagramswebpath); do not pass --diagrams-dir here (that forces filesystem paths).
# Validation script usage: ${LAMDDIR}/scripts/validate_notebook.sh <notebook_file> <expected_min_cells>
# The script will fail the build if the notebook has insufficient cells

%.notes.ipynb.markdown: %.md ${DEPS}
	${PP} $< -o $@ --format notes --snippets-path ${SNIPPETSDIR} --macros-path=$(MACROSDIR) --write-diagrams-dir ${WRITEDIAGRAMSDIR} --to ipynb --code ipynb --replace-notation --edit-links --exercises ${PPFLAGS} 

%.full.ipynb.markdown: %.md ${DEPS}
	${PP} $< -o $@ --format notes --to ipynb --code full --snippets-path ${SNIPPETSDIR} --macros-path=$(MACROSDIR) --edit-links --replace-notation ${PPFLAGS} 

%.slides.ipynb.markdown: %.md ${DEPS}
	${PP} $< -o $@ --format slides --to ipynb --snippets-path ${SNIPPETSDIR} --macros-path=$(MACROSDIR) ${PPFLAGS} 


${BASE}.ipynb: ${BASE}.notes.ipynb.markdown
	pandoc  --template ${TEMPLATESDIR}/pandoc/pandoc-jekyll-ipynb-template \
		--markdown-headings=atx \
		--out ${BASE}.tmp.markdown  ${BASE}.notes.ipynb.markdown
	pandoc 	--lua-filter ${INCLUDESDIR}/ipynb-equations.lua \
		${PDSFLAGS} \
		--out $@ ${BASE}.tmp.markdown
	cp ${BASE}.ipynb ${NOTEBOOKSDIR}/${OUT}.ipynb
	rm ${BASE}.tmp.markdown

${BASE}.full.ipynb: ${BASE}.full.ipynb.markdown
	pandoc  --template ${TEMPLATESDIR}/pandoc/pandoc-jekyll-ipynb-template \
		--markdown-headings=atx \
		--out ${BASE}.tmp.markdown  ${BASE}.full.ipynb.markdown
	pandoc 	--lua-filter ${INCLUDESDIR}/ipynb-equations.lua \
		${PDSFLAGS} \
		--out $@ ${BASE}.tmp.markdown
	cp ${BASE}.full.ipynb ${NOTEBOOKSDIR}/${OUT}.full.ipynb
	rm ${BASE}.tmp.markdown

${BASE}.slides.ipynb: ${BASE}.slides.ipynb.markdown
	pandoc  --template ${TEMPLATESDIR}/pandoc/pandoc-jekyll-ipynb-template \
		--markdown-headings=atx \
		${CITEFLAGS} \
		--out ${BASE}.tmp.markdown  ${BASE}.slides.ipynb.markdown
	pandoc 	--lua-filter ${INCLUDESDIR}/ipynb-equations.lua \
		${PDSFLAGS} \
		--out $@ ${BASE}.tmp.markdown
	cp ${BASE}.slides.ipynb ${NOTEBOOKSDIR}/${OUT}.slides.ipynb
	rm ${BASE}.tmp.markdown
