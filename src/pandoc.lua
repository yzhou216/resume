-- SPDX-FileCopyrightText: 2022-2026 Yiyu Zhou <yiyu@yiyuzhou.io>
--
-- SPDX-License-Identifier: 0BSD OR CC0-1.0

-- Lua filter for every pandoc build of the resume.  Pandoc drops text in
-- the preamble, so pandoc.tex leaves the name in the title and the license
-- notice in the date.  This filter moves both into the body and then adapts
-- the result to output formats whose writers need help.

local Blocks = pandoc.Blocks
local List = pandoc.List
local stringify = pandoc.utils.stringify

-- Copy of meta without the date, which only carried the notice
local function without_date(meta)
  local copy = pandoc.Meta({})
  for key, value in pairs(meta) do
    if key ~= "date" then
      copy[key] = value
    end
  end
  return copy
end

local function notice(meta)
  return meta.date and Blocks({ pandoc.Para(meta.date) }) or Blocks({})
end

-- Name as a heading above the contacts, with the section and entry headings
-- one level below it, and the notice after a rule at the end
local function place(doc)
  local name = doc.meta.title and Blocks({ pandoc.Header(1, doc.meta.title) })
    or Blocks({})
  local body = doc.blocks:walk({
    Header = function(header)
      return pandoc.Header(header.level + 1, header.content, header.attr)
    end,
  })
  local closing = doc.meta.date and Blocks({ pandoc.HorizontalRule() })
    .. notice(doc.meta)
    or Blocks({})
  return pandoc.Pandoc(name .. body .. closing, without_date(doc.meta))
end

local function escape_texinfo(s)
  return (s:gsub("[@{}]", "@%0"))
end

-- Raw Texinfo block of the given lines
local function texinfo_raw(lines)
  return pandoc.RawBlock("texinfo", table.concat(lines, "\n"))
end

-- Text of a heading as an Info node name, which cannot hold commas or colons
local function node_name(header)
  return escape_texinfo((stringify(header.content):gsub("[,:]", "")))
end

-- Texinfo already sets the title in its Top node, so the headings keep
-- their levels, and the notice and a menu of the sections follow the
-- contacts in that node.  Pandoc would number the sections as chapters, so
-- the texinfo filter below writes them as unnumbered nodes instead.
local function place_texinfo(doc)
  local _, first = doc.blocks:find_if(function(block)
    return block.t == "Header"
  end)
  local split = first or #doc.blocks + 1
  local front = Blocks({ table.unpack(doc.blocks, 1, split - 1) })
  local rest = Blocks({ table.unpack(doc.blocks, split) })
  local entries = rest
    :filter(function(block) return block.t == "Header" and block.level == 1 end)
    :map(function(header) return "* " .. node_name(header) .. "::" end)
  local lines = List({ "@menu" }) .. List(entries) .. List({ "@end menu" })
  local menu = #entries == 0 and Blocks({}) or Blocks({ texinfo_raw(lines) })
  local blocks = front .. notice(doc.meta) .. menu .. rest
  return pandoc.Pandoc(blocks, without_date(doc.meta))
end

-- Plain text has neither links nor heading markup, so spell out each URL
-- its text does not already show, and capitalize the section headings as
-- the PDF does
local plain = {
  Link = function(link)
    local shown = stringify(link.content)
    if shown ~= link.target and "mailto:" .. shown ~= link.target then
      return { link, pandoc.Space(), pandoc.Str("<" .. link.target .. ">") }
    end
  end,
  Header = function(header)
    if header.level == 2 then
      local upper = header.content:walk({
        Str = function(str) return pandoc.Str(pandoc.text.upper(str.text)) end,
      })
      return pandoc.Header(header.level, upper, header.attr)
    end
  end,
}

-- Sections become unnumbered nodes.  Info node names must be unique, so
-- entries become plain headings inside the node of their section.  Pandoc
-- garbles the text of mailto links in Texinfo, so they become @email.
local texinfo = {
  Header = function(header)
    if header.level == 1 then
      local name = node_name(header)
      return texinfo_raw({ "@node " .. name, "@unnumbered " .. name })
    else
      local text = escape_texinfo(stringify(header.content))
      return pandoc.RawBlock("texinfo", "@heading " .. text)
    end
  end,
  Link = function(link)
    local address = link.target:match("^mailto:(.+)$")
    if address then
      local shown = stringify(link.content)
      local args = shown == address and address or address .. ", " .. shown
      local email = "@email{" .. escape_texinfo(args) .. "}"
      return pandoc.RawInline("texinfo", email)
    end
  end,
}

-- Pandoc reads every \item as a paragraph, which makes lists loose.  The
-- PDF sets them tight, so their items become plain blocks.
local tight = {
  BulletList = function(list)
    return pandoc.BulletList(list.content:map(function(item)
      return item:map(function(block)
        return block.t == "Para" and pandoc.Plain(block.content) or block
      end)
    end))
  end,
}

local formats = { plain = plain, texinfo = texinfo }

return {
  tight,
  { Pandoc = FORMAT == "texinfo" and place_texinfo or place },
  formats[FORMAT] or {},
}
