-- latex-filter.lua
-- Pandoc Lua filter for LaTeX PDF of the spoiler guide
--
-- Transforms the markdown heading structure for book-class LaTeX:
--   # Title           → removed (template handles title page)
--   ## Table of Contents → removed (template generates LaTeX TOC)
--   ## Part X: Name   → \part{Name} on its own page
--   ## Appendices     → \part{Appendices}
--   ## Other          → \chapter (level 2, maps to chapter)
--   ### Chapter       → shifted to level 2 → \chapter
--   #### Section      → shifted to level 3 → \section
--   ##### Subsection  → shifted to level 4 → \subsection

-- Strip Emph inside BlockQuote so \itshape from the quote environment
-- isn't toggled back to upright by pandoc's \emph{}
function BlockQuote(bq)
  return bq:walk({
    Emph = function(emph)
      return emph.content
    end
  })
end

-- Dense-table fenced divs (`::: dense-table`) wrap appendix reference
-- tables that have many narrow columns + one long Notes column. The
-- HTML version uses CSS .dense-table { font-size: 0.68em }; the LaTeX
-- equivalent is \footnotesize (≈80% of body) plus tighter column
-- separation. \footnotesize is a touch larger than the HTML's 0.68em
-- ratio, but \scriptsize at 0.70 reads as tiny in print.
--
-- For bestiary tables (header: Name | Color | Lvl | Spd | AC | MR% |
-- Attacks | Notes), default pandoc auto-sizing makes Name and Color
-- too cramped and the long Attacks/Notes columns too wide. We detect
-- the bestiary header shape and assign explicit fractional widths.
local function maybe_set_bestiary_widths(blk)
  if blk.tag ~= "Table" then return end
  -- Pull the header cells' text to detect the table shape.
  local headers = {}
  if blk.head and blk.head.rows and blk.head.rows[1] then
    for _, cell in ipairs(blk.head.rows[1].cells) do
      table.insert(headers, pandoc.utils.stringify(cell))
    end
  end
  -- 8-column bestiary tables (Name | Color | Lvl | Spd | AC | MR% |
  -- Attacks | Notes): pandoc auto-sizing makes Name and Color too
  -- cramped and Attacks/Notes too wide.
  if #blk.colspecs == 8
      and headers[1] == "Name" and headers[2] == "Color"
      and headers[3] == "Lvl" and headers[7] == "Attacks"
      and headers[8] == "Notes" then
    -- Print drops Color and MR% (the web keeps them): the bestiary was
    -- 32 pages, and the name and notes carry what matters at the table.
    local function drop_cell(rows, col)
      for _, row in ipairs(rows) do table.remove(row.cells, col) end
    end
    for _, col in ipairs({6, 2}) do
      table.remove(blk.colspecs, col)
      drop_cell(blk.head.rows, col)
      for _, body in ipairs(blk.bodies) do
        drop_cell(body.head, col)
        drop_cell(body.body, col)
      end
      drop_cell(blk.foot.rows, col)
    end
    local widths = {0.20, 0.05, 0.05, 0.05, 0.30, 0.35}
    for i = 1, 6 do
      blk.colspecs[i][2] = widths[i]
    end
  end
  -- 6-column Quest artifacts table (Role | Artifact | Form |
  -- Wear/wield | Carry | #invoke): Form needs room for
  -- "quarterstaff"; Wear/wield carries the longest text.
  if #blk.colspecs == 6
      and headers[1] == "Role" and headers[2] == "Artifact"
      and headers[3] == "Form" and headers[4] == "Wear/wield" then
    -- Form needs to fit "quarterstaff" (12 chars) without overflow;
    -- Wear/wield carries the longest free-form text.
    local widths = {0.05, 0.22, 0.14, 0.24, 0.18, 0.17}
    for i = 1, 6 do
      blk.colspecs[i][2] = widths[i]
    end
  end
end

-- Top-level Table handler. Forces wider columns on a few specific
-- table shapes whose auto-sized layout wraps content awkwardly.
function Table(blk)
  if not blk.colspecs then return end
  local headers = {}
  if blk.head and blk.head.rows and blk.head.rows[1] then
    for _, cell in ipairs(blk.head.rows[1].cells) do
      table.insert(headers, pandoc.utils.stringify(cell))
    end
  end

  -- Useful Corpse Effects tables (Corpse | Effect): widen Corpse so
  -- "Black pudding (glob)", "Gelatinous cube †", etc. fit on one line.
  -- Also suppress the longtable header-repeat: each Corpse|Effect
  -- table is short enough to fit on one page, and longtable was
  -- emitting a phantom "Corpse | Effect" header stacked right above
  -- the real one in the Provisions and Dining section.
  if #blk.colspecs == 2
      and headers[1] == "Corpse" and headers[2] == "Effect" then
    blk.colspecs[1][2] = 0.40
    blk.colspecs[2][2] = 0.60
    return {
      pandoc.RawBlock("latex", "\\begingroup\\let\\endhead\\endfirsthead"),
      blk,
      pandoc.RawBlock("latex", "\\endgroup"),
    }
  end

  -- Field Guide tables (Sym | Class | Notes): pandoc's auto-sizing
  -- makes the Class column narrow enough that "disenchanter" and
  -- "Trappers / lurkers above" hyphenate. Bump Class wide enough
  -- that the longest entry fits without breaking.
  --
  -- Also wrap with `\let\endhead\endfirsthead` so the header is
  -- registered as first-page-only. Without this, longtable's normal
  -- header-repeat behaviour emits a phantom "Sym Class Notes" header
  -- at the top of the next page when the table content ends right at
  -- a page break — which the Field Guide subsections do regularly,
  -- since each is short enough to fit on one page.
  if #blk.colspecs == 3
      and headers[1] == "Sym" and headers[2] == "Class"
      and headers[3] == "Notes" then
    blk.colspecs[1][2] = 0.05
    blk.colspecs[2][2] = 0.22
    blk.colspecs[3][2] = 0.73
    return {
      pandoc.RawBlock("latex", "\\begingroup\\let\\endhead\\endfirsthead"),
      blk,
      pandoc.RawBlock("latex", "\\endgroup"),
    }
  end

  -- Special Symbols table (Sym | What it is | Notes): same phantom-
  -- header hazard as the Field Guide tables — short enough to fit on
  -- one page, so longtable's header-repeat must be suppressed.
  if #blk.colspecs == 3
      and headers[1] == "Sym" and headers[2] == "What it is"
      and headers[3] == "Notes" then
    blk.colspecs[1][2] = 0.07
    blk.colspecs[2][2] = 0.22
    blk.colspecs[3][2] = 0.71
    return {
      pandoc.RawBlock("latex", "\\begingroup\\let\\endhead\\endfirsthead"),
      blk,
      pandoc.RawBlock("latex", "\\endgroup"),
    }
  end

  -- Actions That Exercise and Abuse (Stat | Exercises | Abuses): a
  -- 4-row table that fits on one page, but longtable was emitting a
  -- phantom "Stat | Exercises | Abuses" header above the real one.
  -- Also narrow the Stat column — the three-letter abbreviations
  -- ("Str", "Dex", "Con", "Wis") don't need anything close to a
  -- third of the page width, so give the slack to Exercises and
  -- Abuses where the long action lists need it.
  if #blk.colspecs == 3
      and headers[1] == "Stat" and headers[2] == "Exercises"
      and headers[3] == "Abuses" then
    blk.colspecs[1][2] = 0.07
    blk.colspecs[2][2] = 0.47
    blk.colspecs[3][2] = 0.46
    return {
      pandoc.RawBlock("latex", "\\begingroup\\let\\endhead\\endfirsthead"),
      blk,
      pandoc.RawBlock("latex", "\\endgroup"),
    }
  end

  -- The Wand Table (Price | Wand | Type | Max Charges | Engrave-test
  -- result): pandoc auto-sizes the wand-name column wide enough for
  -- "Secret door detection" and leaves the engrave-test column too
  -- narrow for two-word phrases. Halve the wand column and give
  -- engrave the slack. (Phantom-header wrap is applied by the
  -- Price-table catch-all below.)
  if #blk.colspecs == 5
      and headers[1] == "Price" and headers[2] == "Wand"
      and headers[3] == "Type" and headers[4] == "Max Charges"
      and headers[5] == "Engrave-test result" then
    blk.colspecs[1][2] = 0.10
    blk.colspecs[2][2] = 0.20
    blk.colspecs[3][2] = 0.12
    blk.colspecs[4][2] = 0.15
    blk.colspecs[5][2] = 0.43
    -- fall through to the Price-table phantom-header wrap
  end

  -- Intrinsic and Extrinsic Tables (Property | What it does |
  -- Intrinsic sources | Extrinsic sources): narrow the Property
  -- column ~33% from the default uniform 25% and give the slack to
  -- the three description columns. Also suppress longtable's
  -- header-repeat to avoid the phantom-header bug — the largest
  -- table (Damage resistances, 13 rows) just barely fits on one
  -- page in dense-table small font, and longtable was rendering a
  -- ghost "Property | What it does | …" stub at the top of the
  -- chapter page before the section heading.
  if #blk.colspecs == 4
      and headers[1] == "Property" and headers[2] == "What it does"
      and headers[3] == "Intrinsic sources"
      and headers[4] == "Extrinsic sources" then
    blk.colspecs[1][2] = 0.17
    blk.colspecs[2][2] = 0.28
    blk.colspecs[3][2] = 0.28
    blk.colspecs[4][2] = 0.27
    return {
      pandoc.RawBlock("latex", "\\begingroup\\let\\endhead\\endfirsthead"),
      blk,
      pandoc.RawBlock("latex", "\\endgroup"),
    }
  end

  -- Quoted-price conversion table (Charisma / Markups | Mult | 20 | ... | 500):
  -- The longest label row ("8–10, 11–15^T^, 16–17^T2^") wraps to two
  -- lines unless we widen the label column. Take ~4pt back from the
  -- Mult column (whose widest cell "×0.375" leaves whitespace) and
  -- ~1pt from the 500 column (still wider than auto so "1333" fits).
  if #blk.colspecs == 12 and headers[1] == "Charisma / Markups" and headers[2] == "Mult" then
    blk.colspecs[1][2]  = blk.colspecs[1][2]  + 0.015  -- label: +~5pt
    blk.colspecs[2][2]  = blk.colspecs[2][2]  - 0.012  -- Mult:  −~4pt
    blk.colspecs[12][2] = blk.colspecs[12][2] - 0.003  -- 500:   −~1pt
    return blk
  end

  -- Price-ID tables (Scroll Prices, Spellbook Prices, Potion Prices,
  -- Ring Prices, Amulet Prices, Wand Prices, ...): first column
  -- header is "Price". These are short tables (~6-25 rows each) but
  -- they sit in a long sequence right after the Cha-conversion
  -- longtable, so they regularly end exactly at a page break.
  -- longtable's normal header-repeat behaviour then emits a phantom
  -- "Price <Class>" header at the top of the next page, overlapping
  -- with whatever heading the following section starts with. The fix
  -- is the same as the Field Guide tables: register the header as
  -- first-page-only via \let\endhead\endfirsthead.
  if headers[1] == "Price" and #blk.colspecs >= 2 then
    return {
      pandoc.RawBlock("latex", "\\begingroup\\let\\endhead\\endfirsthead"),
      blk,
      pandoc.RawBlock("latex", "\\endgroup"),
    }
  end

  -- Armor tables (Armor | AC | MC | Wt | Cost | Material | Notes):
  -- pandoc auto-sizes Material too narrow for "dragonhide" (10 chars
  -- vs the "Material" header's 8), causing dragon-scale-mail rows to
  -- render "dragonhideMagic resistance" with no space. Shift ~3% of
  -- linewidth from Notes to Material so "dragonhide" fits.
  if #blk.colspecs == 7
      and headers[1] == "Armor" and headers[2] == "AC"
      and headers[3] == "MC" and headers[4] == "Wt"
      and headers[5] == "Cost" and headers[6] == "Material"
      and headers[7] == "Notes" then
    blk.colspecs[6][2] = blk.colspecs[6][2] + 0.03
    blk.colspecs[7][2] = blk.colspecs[7][2] - 0.03
    return blk
  end

  -- The "Tool | Use" tables in the Tools chapter (containers,
  -- unlocking tools, light sources, musical instruments, other
  -- notable tools): same phantom-header story as the price tables.
  -- One of them ends at the bottom of a page and the next section's
  -- heading gets a ghost "Tool | Use" header overlapping with it.
  if headers[1] == "Tool" and headers[2] == "Use" and #blk.colspecs == 2 then
    return {
      pandoc.RawBlock("latex", "\\begingroup\\let\\endhead\\endfirsthead"),
      blk,
      pandoc.RawBlock("latex", "\\endgroup"),
    }
  end
end

-- Anchors that always carry a "(p. NN)" reference when linked, no
-- matter the surrounding prose. These are chapter-level sections
-- whose proper-noun title appears in the body of the book ("...the
-- gem-throwing negotiation playbook is in Luck and Fortune.") — in
-- print, the page number helps the reader jump there.
local always_pageref = {
  ["ways-to-die-instantly"] = true,
  ["luck-and-fortune"] = true,
  ["field-guide-to-dungeon-fauna"] = true,
  ["a-practical-identification-strategy"] = true,
  ["thrones"] = true,
}

-- "see [X](#anchor)" cross-references: in print, append a page
-- reference like "(p. 63)" after the link, using LaTeX's
-- \pageref*. Triggered when the immediately preceding word is
-- "see" / "See" (or ends with that, to catch "(see"), or when the
-- target is one of the always-pageref section anchors above. The
-- document pass later adds references to links that cross chapter
-- boundaries; ordinary links within a chapter stay uncluttered. The "see" path is also
-- suppressed when the author has already said ", below" or
-- "above" — the reader has been told where to look without needing
-- a page number.
local function append_pageref_to_link(link, label)
  link.content:insert(pandoc.RawInline("latex",
    "~(p.~\\pageref*{" .. label .. "})"))
end

local function link_has_pageref(link, label)
  for _, item in ipairs(link.content) do
    if item.tag == "RawInline"
        and item.format == "latex"
        and item.text:find("\\pageref*{" .. label .. "}", 1, true) then
      return true
    end
  end
  return false
end

-- Symbol columns in the fauna tables link the one-character glyph as well
-- as the class name. The class link carries the useful destination page;
-- putting a page reference on the glyph too produces cramped output such as
-- "c (p. 243) Cockatrices (p. 243)".
local function is_symbol_link(link)
  return pandoc.utils.stringify(link.content):match("^.$") ~= nil
end

function Inlines(inlines)
  local out = pandoc.List({})
  for i, x in ipairs(inlines) do
    out:insert(x)
    if x.tag == "Link"
        and x.target
        and x.target:sub(1, 1) == "#" then
      local label = x.target:sub(2)
      local appended = false
      local symbol = is_symbol_link(x)
      if not symbol and i >= 3
          and inlines[i - 1].tag == "Space"
          and inlines[i - 2].tag == "Str"
          and inlines[i - 2].text:match("[Ss]ee$") then
        -- "see X" path. Suppress when the author has oriented the
        -- reader with ", below" or ", above" near the link.
        local skip = false
        for j = i + 1, math.min(i + 4, #inlines) do
          if inlines[j].tag == "Str"
              and inlines[j].text:match("[Bb]elow")
            or inlines[j].tag == "Str"
              and inlines[j].text:match("[Aa]bove") then
            skip = true
            break
          end
        end
        if not skip then
          append_pageref_to_link(x, label)
          appended = true
        end
      end
      if not symbol and not appended and always_pageref[label] then
        append_pageref_to_link(x, label)
      end
    end
  end
  return out
end

-- Return the identifier when a heading starts a print chapter. Part
-- headings only divide the book; the next level-three heading starts
-- the chapter itself. The two level-two chapters outside parts are
-- handled here as well.
local function chapter_id_for_header(block)
  if block.tag ~= "Header" then return nil end
  local text = pandoc.utils.stringify(block)
  if block.level == 3 then
    return block.identifier
  end
  if block.level == 2
      and text ~= "Table of Contents"
      and text ~= "Appendices"
      and not text:match("^Part %w+: ") then
    return block.identifier
  end
  return nil
end

-- Add a page number to internal links that leave the current chapter.
-- Inlines() above has already handled deliberately worded "see" links;
-- detect its RawInline before adding anything so those references do
-- not appear twice.
local function add_cross_chapter_pagerefs(block, current_chapter,
                                           anchor_chapter)
  return block:walk({
    Inlines = function(inlines)
      local out = pandoc.List({})
      for i, x in ipairs(inlines) do
        out:insert(x)
        if x.tag == "Link"
            and x.target
            and x.target:sub(1, 1) == "#" then
          local label = x.target:sub(2)
          local target_chapter = anchor_chapter[label]
          local already_added = link_has_pageref(x, label)
          if target_chapter
              and target_chapter ~= current_chapter
              and not is_symbol_link(x)
              and not already_added then
            append_pageref_to_link(x, label)
          end
        end
      end
      return out
    end
  })
end

function Div(div)
  for _, class in ipairs(div.classes) do
    if class == "dense-table" then
      for _, b in ipairs(div.content) do
        maybe_set_bestiary_widths(b)
      end
      local result = {
        pandoc.RawBlock("latex",
          "\\begingroup\\footnotesize\\setlength{\\tabcolsep}{3pt}")
      }
      for _, b in ipairs(div.content) do
        table.insert(result, b)
      end
      table.insert(result, pandoc.RawBlock("latex", "\\endgroup"))
      return result
    end
    -- Sentences/paragraphs that only make sense in the HTML build
    -- (interactive widgets, scroll references, etc.) get wrapped in
    -- a `web-only` div. Drop the whole block for the LaTeX/print pipeline.
    if class == "web-only" then
      return {}
    end
    -- Mirror image: `print-only` content is hidden on the web (via
    -- CSS) and visible in print. In LaTeX we just want the contents
    -- to render normally. If we leave the Div in place, Pandoc counts
    -- it as a heading-nesting level, which silently demotes any
    -- headings inside (e.g. ##### -> \subparagraph instead of
    -- \paragraph), and \subparagraph's run-in style confuses
    -- pagination around the longtable that follows. Unwrap and
    -- return the contents directly.
    if class == "print-only" then
      return div.content
    end
  end
end

-- Check if a code block looks like a Sokoban map
local function is_sokoban_map(block)
  if block.tag ~= "CodeBlock" then return false end
  return block.text:match("%^") and block.text:match("[┌┐└┘├┤┬┴┼│─]")
end

-- Centered ASCII-art diagrams: code blocks with box-drawing
-- characters that aren't Sokoban maps and aren't the special
-- Dungeons-of-Doom overview map. Pandoc renders these as a plain
-- verbatim left-flush within the frame, which leaves visible
-- empty space on the right when the diagram is narrower than the
-- column. We pad each line with leading spaces so the block (as a
-- whole) sits centered within the full-width frame, while keeping
-- the box's internal alignment intact.
local function is_centered_box_diagram(block)
  if block.tag ~= "CodeBlock" then return false end
  if block.text:match("Dungeons of Doom") then return false end
  if is_sokoban_map(block) then return false end
  return block.text:match("[┌┐└┘├┤┬┴┼│─]") ~= nil
end

-- Count UTF-8 code points (visual length) instead of bytes; box
-- drawing characters are three bytes each in UTF-8.
local function display_length(s)
  local n = 0
  for _ in s:gmatch("[%z\1-\127\194-\244][\128-\191]*") do
    n = n + 1
  end
  return n
end

-- Escape special LaTeX characters in a plain text string
local function escape_latex(s)
  s = s:gsub("\\", "\\textbackslash{}")
  s = s:gsub("([#$%%&_{}<>~^])", "\\%1")
  return s
end

-- Render an ordered list as plain LaTeX text for side-by-side layout
local function render_instructions(list_block)
  local items = {}
  for i, item in ipairs(list_block.content) do
    local text = pandoc.utils.stringify(pandoc.Pandoc(item))
    table.insert(items, i .. ". " .. escape_latex(text))
  end
  return items
end

-- Add left padding to each line of a code block
local function pad_code(text, spaces)
  local pad = string.rep(" ", spaces)
  local lines = {}
  for line in (text .. "\n"):gmatch("(.-)\n") do
    table.insert(lines, pad .. line)
  end
  return table.concat(lines, "\n")
end

-- Render a centered box-diagram code block. We emit a regular
-- Verbatim (same env Pandoc uses for fenced code blocks, so the
-- font/spacing match the surrounding verbatim style exactly) and
-- pad each line with leading spaces so the diagram block sits
-- visually centered within the full-width frame. The page-break
-- minipage wrap that template.tex applies to the lowercase
-- `verbatim` env doesn't trigger here (we use capital V), so we
-- add it ourselves.
--
-- avail_chars is the number of monospace columns that fit in a
-- linewidth at \footnotesize Source Code Pro (Scale=0.80 in
-- template.tex) on the A5 print column (~4.7 in). Measured by
-- counting where the longest rendered verbatim line lands; 90 is
-- a generous-but-safe figure that gives visible centering without
-- pushing wide diagrams past the right margin.
local function centered_box_diagram(code_block)
  local text = code_block.text
  local max_line = 0
  for line in text:gmatch("[^\n]+") do
    local n = display_length(line)
    if n > max_line then max_line = n end
  end
  local avail_chars = 90
  -- 0.375 = 0.75 * (1/2): half of the available slack, scaled to
  -- 75% so the indent is visible without dominating the diagram.
  local pad = math.max(0, math.floor((avail_chars - max_line) * 0.375))
  local padded = pad > 0 and pad_code(text, pad) or text

  return pandoc.RawBlock("latex",
    "\\begin{minipage}{\\linewidth}\\vspace{0.3em}\n" ..
    "\\begin{Verbatim}[fontsize=\\footnotesize,baselinestretch=0.85," ..
    "frame=single,framesep=0.3em,rulecolor=\\color{codeframe}]\n" ..
    padded .. "\n" ..
    "\\end{Verbatim}\n" ..
    "\\vspace{0.3em}\\end{minipage}")
end

-- Create side-by-side Sokoban layout: map minipage + instructions minipage
local function sokoban_side_by_side(code_block, list_block)
  -- Calculate max line width and line count of the map
  local max_line = 0
  local map_lines = 0
  for line in code_block.text:gmatch("[^\n]+") do
    if #line > max_line then max_line = #line end
    map_lines = map_lines + 1
  end

  -- Wider maps get 35% of page, narrow maps get 29%
  local map_frac = max_line > 25 and 0.35 or 0.29
  local instr_frac = 0.96 - map_frac

  local instructions = render_instructions(list_block)

  -- Split instructions: fit beside the map, overflow goes full-width below.
  -- Each instruction with spacing takes ~1.5 map lines of vertical space.
  local side_count = math.min(#instructions, math.floor(map_lines / 1.5))
  local side_instrs = {}
  local overflow_instrs = {}
  for j = 1, #instructions do
    if j <= side_count then
      table.insert(side_instrs, instructions[j])
    else
      table.insert(overflow_instrs, instructions[j])
    end
  end

  local side_text = table.concat(side_instrs, "\\par\\smallskip\n")

  -- Center the ASCII block within the minipage by padding with spaces.
  -- Estimate ~42 monospace chars per full linewidth at scriptsize.
  local avail_chars = math.floor(42 * map_frac)
  local pad = math.max(0, math.floor((avail_chars - max_line) / 2))
  local padded_map = pad > 0 and pad_code(code_block.text, pad) or code_block.text

  local result =
    "\\begin{minipage}[t]{" .. string.format("%.2f", map_frac) .. "\\linewidth}\n" ..
    "\\begin{Verbatim}[fontsize=\\scriptsize,baselinestretch=0.85," ..
    "frame=single,framesep=0.3em," ..
    "rulecolor=\\color{codeframe}]\n" ..
    padded_map .. "\n" ..
    "\\end{Verbatim}\n" ..
    "\\end{minipage}\\hfill\n" ..
    "\\begin{minipage}[t]{" .. string.format("%.2f", instr_frac) .. "\\linewidth}\n" ..
    "\\small\\raggedright\n" ..
    side_text .. "\n" ..
    "\\end{minipage}\n"

  -- Add overflow instructions full-width below
  if #overflow_instrs > 0 then
    result = result ..
      "\\par\\smallskip\n" ..
      "{\\small\\raggedright " ..
      table.concat(overflow_instrs, "\\par\\smallskip\n") ..
      "\\par}\n"
  end

  result = result .. "\\medskip"

  return pandoc.RawBlock("latex", result)
end

function Pandoc(doc)
  local blocks = doc.blocks
  local new_blocks = {}
  local skip_until_next_h2 = false
  local skip_epigraph = false
  local i = 1

  -- First pass: assign every heading and inline anchor to its chapter.
  -- Pandoc supplies automatic heading identifiers before this filter
  -- runs, so explicit and generated anchors use the same lookup.
  local anchor_chapter = {}
  local mapping_chapter = "frontmatter"
  for _, mapping_block in ipairs(blocks) do
    local new_chapter = chapter_id_for_header(mapping_block)
    if new_chapter and new_chapter ~= "" then
      mapping_chapter = new_chapter
    end
    -- Element:walk visits descendants, not the root element itself.
    if mapping_block.identifier and mapping_block.identifier ~= "" then
      anchor_chapter[mapping_block.identifier] = mapping_chapter
    end
    mapping_block:walk({
      Header = function(header)
        if header.identifier and header.identifier ~= "" then
          anchor_chapter[header.identifier] = mapping_chapter
        end
      end,
      Span = function(span)
        if span.identifier and span.identifier ~= "" then
          anchor_chapter[span.identifier] = mapping_chapter
        end
      end,
      Div = function(div)
        if div.identifier and div.identifier ~= "" then
          anchor_chapter[div.identifier] = mapping_chapter
        end
      end,
    })
  end

  local current_chapter = "frontmatter"

  while i <= #blocks do
    local block = blocks[i]

    local new_chapter = chapter_id_for_header(block)
    if new_chapter and new_chapter ~= "" then
      current_chapter = new_chapter
    end
    block = add_cross_chapter_pagerefs(
      block, current_chapter, anchor_chapter)

    -- Check if we should stop skipping (hit next h2+ after TOC)
    if skip_until_next_h2 and block.tag == "Header" and block.level <= 2 then
      skip_until_next_h2 = false
    end

    if skip_until_next_h2 then
      i = i + 1
      goto continue
    end

    -- Skip the epigraph blockquote right after the title (template handles it)
    if skip_epigraph then
      skip_epigraph = false
      if block.tag == "BlockQuote" then
        i = i + 1
        goto continue
      end
    end

    if block.tag == "Header" then
      local text = pandoc.utils.stringify(block)

      -- Remove document title
      if block.level == 1 then
        skip_epigraph = true
        i = i + 1
        goto continue
      end

      -- Remove Table of Contents section and all content until next ##
      if block.level == 2 and text == "Table of Contents" then
        skip_until_next_h2 = true
        i = i + 1
        goto continue
      end

      -- Part headings → custom LaTeX part page
      if block.level == 2 then
        local part_name = text:match("^Part %w+: (.+)$")
        if part_name then
          table.insert(new_blocks, pandoc.RawBlock("latex",
            "\\clearpage\n" ..
            "\\thispagestyle{partpage}\n" ..
            "\\phantomsection\n" ..
            "\\addcontentsline{toc}{part}{" .. part_name .. "}\n" ..
            "\\vspace*{2in}\n" ..
            "\\begin{center}\n" ..
            "{\\huge\\bfseries " .. part_name .. "}\n" ..
            "\\end{center}\n" ..
            "\\markboth{}{}\n" ..
            "\\clearpage\n" ..
            "\\def\\currentpartname{" .. part_name .. "}"))
          i = i + 1
          goto continue
        end

        if text == "Appendices" then
          table.insert(new_blocks, pandoc.RawBlock("latex",
            "\\clearpage\n" ..
            "\\thispagestyle{partpage}\n" ..
            "\\phantomsection\n" ..
            "\\addcontentsline{toc}{part}{Appendices}\n" ..
            "\\vspace*{2in}\n" ..
            "\\begin{center}\n" ..
            "{\\huge\\bfseries Appendices}\n" ..
            "\\end{center}\n" ..
            "\\markboth{}{}\n" ..
            "\\clearpage\n" ..
            "\\def\\currentpartname{Appendices}"))
          i = i + 1
          goto continue
        end

        -- Non-Part ## headings stay at level 2 → \chapter
      end

      -- How to Use This Book shares the page of Before You Read Further:
      -- a section of that chapter in print, not a chapter of its own.
      if block.level == 3 and text == "How to Use This Book" then
        block.level = 4
      end

      -- Shift ### → level 2 (chapter), #### → level 3 (section), etc.
      if block.level >= 3 then
        block.level = block.level - 1
      end

      -- Keep a section heading off the bottom of a page only when a
      -- table follows it (directly, or after one short paragraph).
      -- The \needspace used to sit inside \titleformat{\section},
      -- where it fired for every section and broke pages early,
      -- leaving the page before a heading half empty (2026-12-05:
      -- moving it here saved two pages with no new stranded headings).
      if block.level == 3 then
        local function is_table(b)
          if not b then return false end
          if b.tag == "Table" then return true end
          if b.tag == "RawBlock" and (b.text:match("longtable")
              or b.text:match("tabular")
              or b.text:match("^\\begingroup\\footnotesize")) then
            return true
          end
          if b.tag == "Div" and b.content[1] then
            return is_table(b.content[1])
          end
          return false
        end
        -- Look past audit comments (raw HTML) to the real content.
        local ahead = {}
        local j = i + 1
        while blocks[j] and #ahead < 2 do
          local b = blocks[j]
          if not (b.tag == "RawBlock" and b.format == "html") then
            table.insert(ahead, b)
          end
          j = j + 1
        end
        local n1, n2 = ahead[1], ahead[2]
        -- A flat 5 lines measured best (292 pages); sizing it to the
        -- intro's length only moved the stranded heading elsewhere and
        -- cost two pages.
        if is_table(n1) or (n1 and (n1.tag == "Para" or n1.tag == "Plain")
            and is_table(n2)) then
          table.insert(new_blocks, pandoc.RawBlock("latex",
            "\\needspace{5\\baselineskip}"))
        end
      end

      -- Break long headings before parenthetical subtitles in LaTeX
      if text:match("Kill You") then
        local inlines = block.content
        for j = 1, #inlines do
          if inlines[j].tag == "Str" and inlines[j].text:match("^%(") then
            table.insert(inlines, j, pandoc.RawInline("latex", "\\\\"))
            block.content = inlines
            break
          end
        end
      end
    end

    -- Make "The Big Picture" code block a floating figure
    if block.tag == "CodeBlock" and block.text:match("Dungeons of Doom") then
      table.insert(new_blocks, pandoc.RawBlock("latex",
        "\\begin{figure}[tp]\n" ..
        "\\centering\n" ..
        "\\begin{minipage}{0.92\\linewidth}\n" ..
        "\\begin{Verbatim}[fontsize=\\footnotesize," ..
        "frame=single,framesep=0.3em," ..
        "rulecolor=\\color{codeframe}]\n" ..
        block.text .. "\n" ..
        "\\end{Verbatim}\n" ..
        "\\end{minipage}\n" ..
        "\\end{figure}"))
      i = i + 1
      goto continue
    end

    -- Sokoban maps: side-by-side with following numbered instructions
    if is_sokoban_map(block) and i + 1 <= #blocks and blocks[i+1].tag == "OrderedList" then
      table.insert(new_blocks, sokoban_side_by_side(block, blocks[i+1]))
      i = i + 2  -- skip both the code block and the list
      goto continue
    end

    -- Centered ASCII-art diagrams (corridor demos, room types,
    -- mines preview): pad each line so the whole block sits
    -- centered within the full-width frame.
    if is_centered_box_diagram(block) then
      table.insert(new_blocks, centered_box_diagram(block))
      i = i + 1
      goto continue
    end

    -- Convert horizontal rules to decorative diamond ornament (centered).
    -- The ornament renders only when the current page already has enough
    -- slack to absorb it; if remaining space is less than ~2 inches the
    -- ornament is silently dropped so the page break would-be-forced by
    -- the ornament doesn't appear (which would leave the diamond alone
    -- at the top of a new mostly-empty page). Stretchable glue on both
    -- sides centers the ornament vertically when it does render.
    if block.tag == "HorizontalRule" then
      table.insert(new_blocks, pandoc.RawBlock("latex",
        "\\par\n" ..
        "\\ifdim\\pagetotal>3in\n" ..
        "\\ifdim\\dimexpr\\pagegoal-\\pagetotal\\relax>1in\n" ..
        "\\vspace*{1em plus 1fill}\n" ..
        "\\begin{center}\n" ..
        "{\\color[gray]{0.45}" ..
        "\\rule[0.35ex]{3em}{0.4pt}" ..
        "\\hspace{0.4em}" ..
        "\\raisebox{-0.1ex}{\\footnotesize\\textrm{◆}}" ..
        "\\hspace{0.4em}" ..
        "\\rule[0.35ex]{3em}{0.4pt}}\n" ..
        "\\end{center}\n" ..
        "\\par\\vspace*{1em plus 1fill}\n" ..
        "\\fi\\fi"))
      i = i + 1
      goto continue
    end

    table.insert(new_blocks, block)
    i = i + 1
    ::continue::
  end

  return pandoc.Pandoc(new_blocks, doc.meta)
end
