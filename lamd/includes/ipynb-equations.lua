-- Keep equations that are written without $$ in Jupyter notebooks.
--
-- Pandoc reads a bare \begin{align} as raw LaTeX, which it passes to MathJax for
-- HTML but drops from notebooks. Turn it into display maths, so that it is
-- written inside $$. Other raw LaTeX is still dropped.
--
-- pptx-slide-layout.lua does the same for PowerPoint: keep the two lists in step.

local EQUATIONS = {
  align = true,
  alignat = true,
  aligned = true,
  cases = true,
  eqnarray = true,
  equation = true,
  gather = true,
  gathered = true,
  multline = true,
  split = true,
}

local function equation(raw)
  if raw.format ~= "tex" and raw.format ~= "latex" then
    return nil
  end
  local name = raw.text:match("^%s*\\begin{(%a+)%*?}")
  if not EQUATIONS[name] then
    return nil
  end
  return pandoc.Math("DisplayMath", "\n" .. raw.text:gsub("^%s+", ""):gsub("%s+$", "") .. "\n")
end

return {
  {
    RawInline = equation,
    RawBlock = function(raw)
      local math = equation(raw)
      return math and pandoc.Para({ math })
    end,
  },
}
