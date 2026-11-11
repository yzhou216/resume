-- SPDX-FileCopyrightText: 2022-2026 Yiyu Zhou <yiyu@yiyuzhou.io>
--
-- SPDX-License-Identifier: 0BSD OR CC0-1.0

-- Pandoc custom writer for Gemtext, the markup of the Gemini protocol.
-- Gemtext has no inline markup and allows links only on lines of their own,
-- so emphasis is dropped and each link in a line of text is repeated as a
-- link line after it.  Gemtext has three heading levels and no rules, so
-- deeper headings share the third level and a rule becomes a blank line.

local List = pandoc.List

-- Lists joined end to end
local function flatten(lists)
  local out = List()
  lists:map(function(list) out:extend(list) end)
  return out
end

-- Whitespace runs collapsed and the ends trimmed
local function tidy(s)
  return (s:gsub("%s+", " "):gsub("^ ", ""):gsub(" $", ""))
end

local quotes = {
  DoubleQuote = { "\u{201C}", "\u{201D}" },
  SingleQuote = { "\u{2018}", "\u{2019}" },
}

-- Plain text of inlines; every link met is appended to links
local function text(inlines, links)
  return table.concat(inlines:map(function(el)
    if el.t == "Str" or el.t == "Code" or el.t == "Math" then
      return el.text
    elseif el.t == "Space" or el.t == "SoftBreak" or el.t == "LineBreak" then
      return " "
    elseif el.t == "Quoted" then
      local q = quotes[el.quotetype]
      return q[1] .. text(el.content, links) .. q[2]
    elseif el.t == "Link" then
      local label = tidy(text(el.content, links))
      links:insert({ url = el.target, label = label })
      return label
    elseif el.t == "Note" or el.content == nil then
      return ""
    else
      return text(el.content, links)
    end
  end))
end

-- Link line, omitting the label when it only repeats the URL
local function link_line(link)
  return link.label == link.url and "=> " .. link.url
    or "=> " .. link.url .. " " .. link.label
end

-- Lines for a run of inlines with no hard breaks.  A run that is nothing but
-- a link becomes just its link line.
local function render_run(inlines, prefix)
  local links = List()
  local line = tidy(text(inlines, links))
  local lone = #links == 1 and links[1].label == line and prefix == ""
  local lines = (line == "" or lone) and List() or List({ prefix .. line })
  return lines .. links:map(link_line)
end

-- Inlines split at hard line breaks
local function runs(inlines)
  local out = List({ List() })
  inlines:map(function(el)
    if el.t == "LineBreak" then
      out:insert(List())
    else
      out[#out]:insert(el)
    end
  end)
  return out
end

local function render_inlines(inlines)
  return flatten(runs(inlines):map(function(run)
    return render_run(run, "")
  end))
end

local function render_blocks(blocks)
  return flatten(blocks:map(function(block)
    if block.t == "Header" then
      -- Name and sections stand apart from their content; entries do not
      local level = math.min(block.level, 3)
      local title = tidy(text(block.content, List()))
      local line = string.rep("#", level) .. " " .. title
      return level < 3 and List({ "", line, "" }) or List({ "", line })
    elseif block.t == "HorizontalRule" then
      return List({ "" })
    elseif block.t == "Para" or block.t == "Plain" then
      return render_inlines(block.content)
    elseif block.t == "BulletList" or block.t == "OrderedList" then
      return flatten(block.content:map(function(item)
        local sep = { pandoc.Space() }
        return render_run(pandoc.utils.blocks_to_inlines(item, sep), "* ")
      end))
    elseif block.t == "Div" or block.t == "BlockQuote" then
      return render_blocks(block.content)
    else
      local s = tidy(pandoc.utils.stringify(block))
      return s == "" and List() or List({ s })
    end
  end))
end

-- Lines without leading blanks or runs of more than one blank
local function squeeze(lines)
  return lines:filter(function(line, i)
    return line ~= "" or (i > 1 and lines[i - 1] ~= "")
  end)
end

function Writer(doc, opts)
  return table.concat(squeeze(render_blocks(doc.blocks)), "\n") .. "\n"
end
