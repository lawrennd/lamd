-- Keep the title, text and figures of a slide together in PowerPoint (CIP-001D).
--
-- Pandoc's PPTX writer puts whatever follows a picture or table on a new slide
-- with no title, and drops text under a picture in a column, any second picture
-- in a column and any third column. This filter rearranges each slide into
-- something pandoc keeps whole. Where one slide must become several, each
-- repeats the title.
--
-- A slide is handled as a list of items, {block, kind, notes}. The kind is
-- "text", "figure" (a picture or a table) or "columns". Speaker notes belong to
-- the item they follow and move with it.

local SLIDE_LEVEL = 2

local function is_para(block)
  return block.t == "Para" or block.t == "Plain"
end

local function has_class(block, class)
  return block.t == "Div" and block.classes:includes(class)
end

-- The image that an inline shows: itself, or the one inside a link.
local function image_of(inline)
  if not inline then
    return nil
  elseif inline.t == "Image" then
    return inline
  elseif inline.t == "Link" and #inline.content == 1 and inline.content[1].t == "Image" then
    return inline.content[1]
  end
end

local function has_math(inlines)
  local found = false
  pandoc.Span(inlines):walk({
    Math = function()
      found = true
    end,
  })
  return found
end

local function extend(list, more)
  for _, value in ipairs(more) do
    list[#list + 1] = value
  end
  return list
end

-- A copy of a picture paragraph with the given text underneath the picture.
local function with_caption(block, inlines)
  local copy = block:clone()
  copy.content = copy.content:map(function(inline)
    if inline.t == "Link" then
      inline.content = inline.content:map(function(image)
        image.caption = inlines
        return image
      end)
    else
      inline.caption = inlines
    end
    return inline
  end)
  return copy
end

-- Pandoc writes invalid XML for maths in a table, and before 3.5 for maths in a
-- title, so PowerPoint cannot open the deck cleanly. Show that maths as text,
-- as pandoc does for HTML without MathJax: letters, symbols and sub- and
-- superscripts survive, a simple fraction becomes a/b, and anything harder is left
-- as LaTeX.
local function maths_to_text(element)
  return element:walk({
    Math = function(math)
      math.text = math.text:gsub("\\[dt]?frac%s*{([^{}]*)}%s*{([^{}]*)}", function(top, bottom)
        local function term(part)
          return part:match("^\\?%w+$") and part or "(" .. part .. ")"
        end
        return "{" .. term(top) .. "/" .. term(bottom) .. "}"
      end)
      local html = pandoc.write(pandoc.Pandoc({ pandoc.Plain({ math }) }), "html", { html_math_method = "plain" })
      return pandoc.utils.blocks_to_inlines(pandoc.read(html, "html").blocks)
    end,
  })
end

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

-- An equation environment written without $$ reaches here as raw LaTeX, which
-- pandoc passes to MathJax for Reveal but drops from PowerPoint.
local function equation(raw)
  if raw.format ~= "tex" and raw.format ~= "latex" then
    return nil
  end
  local name, star, body = raw.text:match("^%s*\\begin{(%a+)(%*?)}(.*)\\end{%1%2}%s*$")
  if not EQUATIONS[name] then
    return nil
  end
  body = body:gsub("\\label%s*%b{}", ""):gsub("\\nonumber%f[%A]", ""):gsub("\\notag%f[%A]", "")
  if name == "equation" then
    return pandoc.Math("DisplayMath", body)
  end
  return pandoc.Math("DisplayMath", "\\begin{" .. name .. star .. "}" .. body .. "\\end{" .. name .. star .. "}")
end

local RAW_EQUATIONS = {
  RawInline = equation,
  RawBlock = function(raw)
    local math = equation(raw)
    return math and pandoc.Para({ math })
  end,
}

local TITLE_MATHS_BROKEN = PANDOC_VERSION < pandoc.types.Version("3.5")

-- Items -----------------------------------------------------------------------

local BREAKS = { Space = true, SoftBreak = true, LineBreak = true }

local function text_item(inlines)
  while inlines[1] and BREAKS[inlines[1].t] do
    inlines:remove(1)
  end
  while inlines[1] and BREAKS[inlines[#inlines].t] do
    inlines:remove()
  end
  return inlines[1] and { block = pandoc.Para(inlines), kind = "text", notes = {} }
end

-- Split a paragraph into its pictures and the text around them. Pandoc drops a
-- picture that has text before it in the same paragraph.
local function paragraph_items(block)
  local items, text = {}, pandoc.List()
  local function flush()
    items[#items + 1] = text_item(text)
    text = pandoc.List()
  end
  for _, inline in ipairs(block.content) do
    local image = image_of(inline)
    if image then
      flush()
      local picture = pandoc.Para({ inline })
      -- Pandoc before 3.5 writes invalid XML for maths in a caption.
      local caption = has_math(image.caption) and image.caption or nil
      if caption then
        picture = with_caption(picture, {})
      end
      items[#items + 1] = { block = picture, kind = "figure", notes = {} }
      items[#items + 1] = caption and text_item(caption)
    else
      text:insert(inline)
    end
  end
  flush()
  return items
end

local function has_picture(block)
  for _, inline in ipairs(block.content) do
    if image_of(inline) then
      return true
    end
  end
  return false
end

-- Pandoc 3 reads a captioned picture as a Figure, which its PPTX writer can lay
-- over other text. A picture paragraph with the same caption is placed properly.
local function unwrap_figure(block)
  local inner = block.content[1]
  if #block.content == 1 and is_para(inner) and #inner.content == 1 and image_of(inner.content[1]) then
    return pandoc.Para(inner.content)
  end
  return block
end

local function itemise(blocks)
  local items, waiting = {}, {}
  for _, block in ipairs(blocks) do
    if block.t == "Figure" then
      block = unwrap_figure(block)
    elseif block.t == "Table" then
      block = maths_to_text(block)
    end
    if has_class(block, "notes") then
      local last = items[#items]
      table.insert(last and last.notes or waiting, block)
    elseif is_para(block) and has_picture(block) then
      extend(items, paragraph_items(block))
    elseif block.t == "Table" or block.t == "Figure" then
      items[#items + 1] = { block = block, kind = "figure", notes = {} }
    elseif has_class(block, "columns") then
      items[#items + 1] = { block = block, kind = "columns", notes = {} }
    elseif block.t ~= "RawBlock" or block.format == "openxml" then
      -- Other raw blocks, mostly comments, show nothing in PowerPoint.
      items[#items + 1] = { block = block, kind = "text", notes = {} }
    end
  end
  if items[1] then
    items[1].notes = extend(waiting, items[1].notes)
  end
  return items, waiting
end

local function count(items, kind)
  local n = 0
  for _, item in ipairs(items) do
    if item.kind == kind then
      n = n + 1
    end
  end
  return n
end

-- The content of some items, followed by their notes.
local function blocks_of(items)
  local blocks, notes = {}, {}
  for _, item in ipairs(items) do
    blocks[#blocks + 1] = item.block
    extend(notes, item.notes)
  end
  return extend(blocks, notes)
end

local function can_caption(figure, text)
  if not (figure and text and figure.kind == "figure" and text.kind == "text") then
    return false
  end
  if not (is_para(figure.block) and is_para(text.block)) then
    return false
  end
  return #image_of(figure.block.content[1]).caption == 0 and not has_math(text.block.content)
end

local function captioned(figure, text)
  return {
    block = with_caption(figure.block, text.block.content),
    kind = "figure",
    notes = extend(extend({}, figure.notes), text.notes),
  }
end

-- When each picture has at most one paragraph after it, and nothing else is on
-- the slide, put each paragraph underneath its picture.
local function caption_pictures(items)
  local result, i = {}, 1
  while items[i] do
    if items[i].kind ~= "figure" then
      return items
    elseif can_caption(items[i], items[i + 1]) then
      result[#result + 1] = captioned(items[i], items[i + 1])
      i = i + 2
    else
      result[#result + 1] = items[i]
      i = i + 1
    end
  end
  return result
end

-- Layout ----------------------------------------------------------------------

local function side_by_side(left, right)
  return {
    pandoc.Div({
      pandoc.Div(blocks_of(left), pandoc.Attr("", { "column" })),
      pandoc.Div(blocks_of(right), pandoc.Attr("", { "column" })),
    }, pandoc.Attr("", { "columns" })),
  }
end

local function take(items, first, last)
  return table.move(items, first, last, 1, {})
end

-- The items in a column, with any columns nested inside it opened out.
local function column_items(column)
  local items = {}
  for _, item in ipairs((itemise(column.content))) do
    if item.kind == "columns" then
      for _, inner in ipairs(item.block.content) do
        if inner.t == "Div" then
          extend(items, column_items(inner))
        end
      end
    else
      items[#items + 1] = item
    end
  end
  if #items == 2 and can_caption(items[1], items[2]) then
    return { captioned(items[1], items[2]) }
  elseif #items == 2 and can_caption(items[2], items[1]) then
    return { captioned(items[2], items[1]) }
  end
  return items
end

local arrange

-- One or two columns, given as lists of items, with the items around them.
local function arrange_columns(before, left, right, after)
  local slides = {}
  local loose = count(before, "text") == #before and count(after, "text") == #after
  local host = loose and (count(left, "figure") == 0 and left or count(right, "figure") == 0 and right)
  if host then
    local text = extend(extend(extend({}, before), host), after)
    if host == left then
      left = text
    else
      right = text
    end
    before, after = {}, {}
  end
  extend(slides, arrange(before))

  local function crowded(column)
    return count(column, "figure") > 1 or (count(column, "figure") == 1 and #column > 1)
  end
  if #right == 0 or (crowded(left) and count(right, "figure") > 0) or (crowded(right) and count(left, "figure") > 0) then
    -- Text with a picture in both columns: pandoc's layout for that overflows.
    extend(slides, arrange(left))
    extend(slides, arrange(right))
  elseif crowded(left) or crowded(right) then
    -- One column has only text: collect all the text there.
    local text, figures = {}, {}
    for _, item in ipairs(extend(extend({}, left), right)) do
      table.insert(item.kind == "figure" and figures or text, item)
    end
    local first = { figures[1] }
    slides[#slides + 1] = crowded(left) and side_by_side(first, text) or side_by_side(text, first)
    extend(slides, arrange(take(figures, 2, #figures)))
  else
    slides[#slides + 1] = side_by_side(left, right)
  end
  return extend(slides, arrange(after))
end

-- Arrange items into slides, each a list of blocks without its title.
arrange = function(items)
  if #items == 0 then
    return {}
  end

  for i, item in ipairs(items) do
    if item.kind == "columns" then
      local columns = {}
      for _, column in ipairs(item.block.content) do
        if column.t == "Div" then
          columns[#columns + 1] = column_items(column)
        end
      end
      local last = columns[#columns] or {}
      if last[#last] then
        extend(last[#last].notes, item.notes)
      end
      local slides = {}
      for c = 1, math.max(#columns, 1), 2 do
        local before = c == 1 and take(items, 1, i - 1) or {}
        local after = c + 2 > #columns and take(items, i + 1, #items) or {}
        extend(slides, arrange_columns(before, columns[c] or {}, columns[c + 1] or {}, after))
      end
      return slides
    end
  end

  items = caption_pictures(items)
  local figures = count(items, "figure")
  if figures == 0 or (figures == 1 and items[#items].kind == "figure") then
    return { blocks_of(items) }
  elseif figures == 1 then
    local text, figure = {}, {}
    for _, item in ipairs(items) do
      table.insert(item.kind == "figure" and figure or text, item)
    end
    return { side_by_side(text, figure) }
  elseif figures == 2 and #items == 2 then
    return { side_by_side({ items[1] }, { items[2] }) }
  end

  -- Several figures: a slide for each, with the text that leads up to it. Text
  -- after the last figure stays with that figure.
  local slides, part, seen = {}, {}, 0
  for _, item in ipairs(items) do
    part[#part + 1] = item
    if item.kind == "figure" then
      seen = seen + 1
      if seen < figures then
        extend(slides, arrange(part))
        part = {}
      end
    end
  end
  return extend(slides, arrange(part))
end

-- Animation frames ------------------------------------------------------------

-- The number of frames in the longest animation on the slide.
local function frame_count(blocks)
  local seen, longest = {}, 0
  pandoc.Div(blocks):walk({
    Div = function(div)
      if has_class(div, "lamd-frame") then
        local group = div.attributes.group or ""
        seen[group] = (seen[group] or 0) + 1
        longest = math.max(longest, seen[group])
      end
    end,
  })
  return longest, seen
end

-- The slide as Reveal shows it with its sliders at the given frame.
local function at_frame(blocks, frame, totals)
  local seen = {}
  return pandoc.Div(blocks):walk({
    traverse = "topdown",
    Div = function(div)
      if has_class(div, "lamd-frame") then
        local group = div.attributes.group or ""
        seen[group] = (seen[group] or 0) + 1
        if seen[group] == math.min(frame, totals[group]) then
          return div.content, false
        end
        return {}, false
      end
    end,
  }).content
end

-- Document --------------------------------------------------------------------

local function add_slide(title, blocks, output)
  local frames, totals = frame_count(blocks)
  local slides = {}
  for frame = 1, math.max(frames, 1) do
    local content = frames > 0 and at_frame(blocks, frame, totals) or blocks
    local items, notes = itemise(content)
    extend(slides, #items > 0 and arrange(items) or { notes })
  end
  for i, slide in ipairs(slides) do
    if title then
      local heading = title:clone()
      if i > 1 then
        heading.identifier = ""
      end
      output[#output + 1] = heading
    elseif i > 1 then
      output[#output + 1] = pandoc.HorizontalRule()
    end
    extend(output, slide)
  end
end

function Pandoc(doc)
  local output, title, blocks = {}, nil, {}
  for _, block in ipairs(doc.blocks:walk(RAW_EQUATIONS)) do
    local heading = block.t == "Header" and block.level <= SLIDE_LEVEL
    if heading or block.t == "HorizontalRule" then
      add_slide(title, blocks, output)
      title, blocks = nil, {}
      if heading and TITLE_MATHS_BROKEN then
        block = maths_to_text(block)
      end
      if heading and block.level == SLIDE_LEVEL then
        title = block
      else
        -- A rule, or a section heading, which pandoc gives a slide of its own.
        output[#output + 1] = block
      end
    else
      blocks[#blocks + 1] = block
    end
  end
  add_slide(title, blocks, output)
  doc.blocks = output
  return doc
end
