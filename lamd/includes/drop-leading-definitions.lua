-- Pandoc starts a slide for anything that precedes the first heading. LaMD's
-- macro files leave comments and LaTeX definitions there, which show nothing
-- but gave every deck a blank slide after its title. Drop them, stopping at the
-- first block that has something to show.
--
-- Pandoc has already applied \newcommand to the maths by the time this runs.
-- For Beamer, definitions belong in the preamble: see beamer-definitions-begin.tex.

local DEFINITIONS = {
  "\\definecolor%s*%b{}%s*%b{}%s*%b{}",
  "\\DeclareMathOperator%*?%s*%b{}%s*%b{}",
  "\\%a*command%*?%s*%b{}%s*%b[]%s*%b[]%s*%b{}",
  "\\%a*command%*?%s*%b{}%s*%b[]%s*%b{}",
  "\\%a*command%*?%s*%b{}%s*%b{}",
  "\\%a*command%*?%s*\\%a+%s*%b{}",
}

local function shows_nothing(block)
  if block.t ~= "RawBlock" then
    return false
  end
  local text = block.text
  if block.format:match("^html") then
    text = text:gsub("<!%-%-.-%-%->", "")
  elseif block.format == "tex" or block.format == "latex" then
    for _, definition in ipairs(DEFINITIONS) do
      text = text:gsub(definition, "")
    end
  end
  return text:match("^%s*$") ~= nil
end

function Pandoc(doc)
  while doc.blocks[1] and shows_nothing(doc.blocks[1]) do
    table.remove(doc.blocks, 1)
  end
  return doc
end
