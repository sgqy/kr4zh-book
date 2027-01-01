-- SPDX-License-Identifier: MIT
-- 《韩语DLC》版式的 Lua 部分：韩文标记、注音、颜色、边栏排布、出页检查、大纲数据、索引、查重复
local M = {
  out = "screen",      -- screen 屏幕版 / print 印刷版（CMYK）
  level = 3,           -- 颜色用量：3 最多，0 只剩标题
  hanja = "all",       -- 汉字注音：all 全注 / first 首次出现 / hard 只注没学过的 / none 不注
  gaplimit = 20,       -- 章内页尾留白上限，单位 mm
  cardlimit = 40,      -- 计划卡片一张不拆成两页，上限放宽
  cards = false,       -- 正在排计划卡片
  chapter_end = false,
}

local nid = node.id
local HLIST, VLIST, RULE, GLUE, KERN, GLYPH, DISC, WHATSIT, MATH, MKERN =
  nid("hlist"), nid("vlist"), nid("rule"), nid("glue"), nid("kern"),
  nid("glyph"), nid("disc"), nid("whatsit"), nid("math"), nid("margin_kern")
local USERDEF, LITERAL = node.subtype("user_defined"), node.subtype("pdf_literal")
local COLORSTACK = node.subtype("pdf_colorstack")
local LINE, CELL
for k, v in pairs(node.subtypes("hlist")) do
  if v == "line" then LINE = k elseif v == "cell" then CELL = k end
end
local RUNNING = -1073741824
local MM = tex.sp("1mm")
local BP = tex.sp("1bp")
local UID = luatexbase.new_whatsit("krbook")

-- ---------- 小工具 ----------
local function readfile(name)
  local path = kpse.find_file(name, "tex") or name
  local f = assert(io.open(path, "rb"), "打不开 " .. name)
  local s = f:read("a")
  f:close()
  return (s:gsub("^\239\187\191", ""):gsub("\r\n", "\n"))
end

-- 读 TSV：首行是列名，返回以列名为键的行
function M.tsv(name)
  local rows, head = {}, nil
  for line in readfile(name):gmatch("[^\n]+") do
    local cols = {}
    for c in (line .. "\t"):gmatch("(.-)\t") do cols[#cols + 1] = c end
    if not head then
      head = cols
    elseif line:sub(1, 1) ~= "#" then
      local r = {}
      for i, h in ipairs(head) do r[h] = cols[i] or "" end
      rows[#rows + 1] = r
    end
  end
  return rows
end

-- 满一千加千分位
local function commas(n) return (tostring(n):gsub("^(%d+)(%d%d%d)$", "%1,%2")) end

local function chars(s)
  local t = {}
  for _, c in utf8.codes(s) do t[#t + 1] = utf8.char(c) end
  return t
end

-- PDF 书签用的 UTF-16BE，写成八进制转义
function M.utf16(s)
  local out = { "\\376\\377" }
  local function put(u) out[#out + 1] = string.format("\\%03o\\%03o", u >> 8, u & 255) end
  for _, c in utf8.codes(s) do
    if c > 0xFFFF then
      c = c - 0x10000
      put(0xD800 + (c >> 10))
      put(0xDC00 + (c & 0x3FF))
    else
      put(c)
    end
  end
  return table.concat(out)
end

-- 韩文字体会把半角标点和数字换成专用字形，luaotfload 给它们记的是全角编码。
-- 改回半角，从 PDF 里复制的韩文才能直接拿去查词典
local halfwidth = {}
luatexbase.add_to_callback("luaotfload.patch_font", function(f)
  local key = f.psname or f.fullname
  if not key or not key:find("CJK") or not f.characters then return end
  if not halfwidth[key] then
    local t = {}
    for c, g in pairs(f.characters) do
      local u = c >= 0xF0000 and type(g.tounicode) == "string" and #g.tounicode == 4 and tonumber(g.tounicode, 16)
      if u and u >= 0xFF01 and u <= 0xFF5E then t[c] = string.format("%04X", u - 0xFEE0) end
    end
    halfwidth[key] = t
  end
  for c, u in pairs(halfwidth[key]) do
    if f.characters[c] then f.characters[c].tounicode = u end
  end
end, "krbook.halfwidth")

-- 谚文只在空格处换行。一长串名词中间只有间隔号时，也可以在间隔号后面换行；“3·1운동”“초·중등”不拆
luatexbase.add_to_callback("pre_linebreak_filter", function(head)
  local glyph = node.id("glyph")
  local function hangul(n) return n and n.id == glyph and n.char >= 0xAC00 and n.char <= 0xD7A3 end
  for n in node.traverse_id(glyph, head) do
    local before = n.prev and n.prev.id == glyph and n.prev.char == 0x29 or hangul(n.prev) and hangul(n.prev.prev)
    if n.char == 0xB7 and hangul(n.next) and before then
      local p = node.new("penalty")
      p.penalty = 50
      node.insert_after(head, n, p)
    end
  end
  return true
end, "krbook.middot", 1)

-- ---------- 颜色 ----------
M.colors = {}
local function pdfcolor(name, stroke)
  local c = M.colors[name]
  if M.out == "print" then
    return string.format("%.3f %.3f %.3f %.3f %s", c.cmyk[1], c.cmyk[2], c.cmyk[3], c.cmyk[4], stroke and "K" or "k")
  end
  return string.format("%.3f %.3f %.3f %s", c.rgb[1], c.rgb[2], c.rgb[3], stroke and "RG" or "rg")
end

function M.setup_colors(out)
  M.out = out
  for _, r in ipairs(M.tsv("colors.tsv")) do
    local c = { rgb = {}, cmyk = {} }
    for h in r["屏幕RGB"]:gmatch("%x%x") do c.rgb[#c.rgb + 1] = tonumber(h, 16) / 255 end
    for v in r["印刷CMYK"]:gmatch("[%d.]+") do c.cmyk[#c.cmyk + 1] = tonumber(v) / 100 end
    M.colors[r["名称"]] = c
    local model, spec = "HTML", r["屏幕RGB"]
    if out == "print" then model, spec = "cmyk", table.concat(c.cmyk, ",") end
    tex.sprint(string.format("\\definecolor{kr%s}{%s}{%s}", r["名称"], model, spec))
  end
end

-- ---------- 韩文标记 ----------
-- {한글|漢字}      上方注汉字；{한글|漢字|!} 表示没学过的词，hard 模式也注
-- <는>             助词、词尾
-- <<아서>>         本课要讲的语法
-- [같이=가치]      拼写和读音不同，等号后写实际发音
M.seen_hanja, M.seen_sound = {}, {}

local function ruby(hangul, hanja, flag)
  local h, j = chars(hangul), chars(hanja)
  if #h ~= #j then
    tex.error(string.format("谚文和汉字字数不等：%s / %s", hangul, hanja))
    return hangul
  end
  local show = M.hanja == "all"
    or (M.hanja == "first" and not M.seen_hanja[hangul .. hanja])
    or (M.hanja == "hard" and flag == "!")
  M.seen_hanja[hangul .. hanja] = true
  if not show then return hangul end
  local out = {}
  for i = 1, #h do out[i] = "\\krcell{" .. h[i] .. "}{" .. j[i] .. "}" end
  return table.concat(out)
end

-- 汉文：每个汉字上面注谚文读音，字和字之间可以换行
function M.hm(hanja, hangul)
  local h, j, out = chars(hanja), chars(hangul), {}
  if #h ~= #j then
    tex.error(string.format("汉字和读音字数不等：%s / %s", hanja, hangul))
    return
  end
  for i = 1, #h do out[i] = "\\krcell{" .. h[i] .. "}{" .. j[i] .. "}" end
  tex.sprint(table.concat(out, "\\penalty100\\hskip0pt plus.3pt\\relax "))
end

function M.plain(s)
  s = s:gsub("%[([^%[%]=]-)=[^%[%]=]-%]", "%1")
  s = s:gsub("{([^{}|]+)|[^{}]-}", "%1")
  return (s:gsub("<<(.-)>>", "%1"):gsub("<(.-)>", "%1"))
end

function M.markup(s)
  -- 边栏生词自带读音，同一个词就不再单独出读音提示
  for w in s:gmatch("\\g%s*{([^{}]*)}") do
    local r = M.find(w)
    if r and r["发音"] ~= "" then M.seen_sound[r["谚文"] .. r["发音"]] = true end
  end
  s = s:gsub("%[([^%[%]=]-)=([^%[%]=]-)%]", function(a, b)
    return "\\krsound{" .. a .. "}{" .. M.plain(a) .. "}{" .. b .. "}"
  end)
  s = s:gsub("{([^{}|]+)|([^{}|]+)|?(!?)}", ruby)
  s = s:gsub("<<(.-)>>", "\\krtarget{%1}")
  return (s:gsub("<(.-)>", "\\krgram{%1}"))
end

local reading = {} -- 最近一段韩文在哪个文件的哪一行
function M.K(s)
  reading = { file = status.filename, line = status.linenumber }
  tex.sprint(M.markup(s))
end

-- 课末重读：去掉汉字、标记和边栏，只留谚文
M.texts = {}
local MARGIN = { g = 1, side = 1, gform = 2, gphrase = 3, sidenote = 2, sidewarn = 2 }
function M.bare(s)
  s = M.plain(s)
  for cmd, n in pairs(MARGIN) do s = s:gsub("\\" .. cmd .. "%s*" .. string.rep("%b{}%s*", n), " ") end
  return s
end
function M.saywidth(t) -- 名字占几个字宽：有四个字的名字就放宽
  for name in (t or ""):gmatch("\\say%s*{([^}]*)}") do if utf8.len(name) >= 4 then return "3.9" end end
  return "3.2"
end
function M.again(name)
  if not M.texts[name] then tex.error("没有存过这篇课文：" .. name) return end
  tex.sprint(M.bare(M.texts[name]))
end

-- 同一课里，每个读音提示只进一次边栏
function M.soundnote(word, pron)
  local key = word .. pron
  if M.level < 2 or M.dry or M.seen_sound[key] then return end
  M.seen_sound[key] = true
  tex.sprint("\\side{\\ko{" .. word .. "}\\krpron{" .. pron .. "}}")
end

-- ---------- 发音：表面谚文 → 宽式 IPA ----------
local ON = { "k", "k͈", "n", "t", "t͈", "ɾ", "m", "p", "p͈", "s", "s͈", "", "t͡ɕ", "t͡ɕ͈", "t͡ɕʰ", "kʰ", "tʰ", "pʰ", "h" }
local VO = { [0] = "ɡ", [3] = "d", [7] = "b", [12] = "d͡ʑ" }
local VW = { "a", "e", "ja", "je", "ʌ", "e", "jʌ", "je", "o", "wa", "we", "we", "jo", "u", "wʌ", "we", "wi", "ju", "ɯ", "ɰi", "i" }
local CO = { [0] = "", [1] = "k̚", [4] = "n", [7] = "t̚", [8] = "l", [16] = "m", [17] = "p̚", [21] = "ŋ" }
local PALATAL = { [2] = true, [3] = true, [6] = true, [7] = true, [12] = true, [16] = true, [17] = true, [20] = true }

function M.ipa(s)
  local out, voiced, prev, first = {}, false, nil, true
  for _, u in utf8.codes(s) do
    if u >= 0xAC00 and u <= 0xD7A3 then
      local n = u - 0xAC00
      local o, v, c = n // 588, n % 588 // 28, n % 28
      if not CO[c] then tex.error("发音栏里不能有这个收音：" .. utf8.char(u)) return s end
      local on = ON[o + 1]
      if voiced and VO[o] then on = VO[o] end
      if o == 5 and prev == 8 then on = "l" end
      if (o == 9 or o == 10) and PALATAL[v] then on = (o == 9) and "ɕ" or "ɕ͈" end
      if not first then out[#out + 1] = "." end
      out[#out + 1] = on .. VW[v + 1] .. CO[c]
      voiced = c == 0 or c == 4 or c == 8 or c == 16 or c == 21
      prev, first = c, false
    elseif u == 32 then
      out[#out + 1] = " "
      voiced, prev, first = false, nil, true
    elseif u == 0x2D0 then -- 长音符号，韩语词典会标，本书不标
    else
      tex.error("发音栏里有不认识的字符：" .. utf8.char(u))
      return s
    end
  end
  return table.concat(out)
end

-- ---------- 词库 ----------
local lexicon, spelled -- 词库按行排；spelled 按谚文分，同形词放在一起
function M.lex()
  if not lexicon then
    lexicon, spelled = M.tsv("lexicon.tsv"), {}
    for _, r in ipairs(lexicon) do
      local w = r["谚文"]
      spelled[w] = spelled[w] or {}
      table.insert(spelled[w], r)
    end
  end
  return lexicon
end

-- 查一个词。有同形词时写明汉字：구호=救護，没有汉字的写 자국=。第二个返回值为真，表示有同形词却没有写明
function M.find(word)
  local w, han = word:match("^(.-)=(.*)$")
  M.lex()
  local same = spelled[w or word] or {}
  for _, r in ipairs(same) do
    if not w or r["汉字"] == han then return r, not w and #same > 1 end
  end
end

-- 边栏生词：谚文、汉字、实际发音（和拼写不同才写）、中文、日语。第三册看汉字就懂的词，只印谚文、汉字和发音
function M.gloss(word)
  local r, vague = M.find(word)
  if not r then tex.error("词库里没有：" .. word) return end
  if vague then tex.error("有同形词，要写明汉字：" .. word) return end -- 词库以后收了同形词，前面课的旁注也不会悄悄换成另一个词
  local han = r["汉字"] ~= "" and ("\\,\\krhan{" .. r["汉字"] .. "}") or ""
  local pron = r["发音"] ~= "" and ("\\penalty0\\krpron{" .. r["发音"]:match("^[^/]+") .. "}") or "" -- 有两种读音时用第一种
  local plain = M.vol == 3 and (r["分组"] == "A" or r["中文"] == "")
  tex.sprint(string.format("\\krglossline{\\ko{%s}%s%s}{%s}{%s}", r["谚文"], han, pron, plain and "" or r["中文"], plain and "" or r["日语"]))
end

-- 词表的一格
local cells = {
  ["谚文"] = function(r) return "\\krword{" .. r["谚文"] .. "}" end,
  ["汉字"] = function(r) return r["汉字"] == "" and "" or ("\\krhan{" .. r["汉字"] .. "}") end,
  ["发音"] = function(r) return "\\ipa{" .. M.ipa(r["发音"]:match("^[^/]+") or r["谚文"]) .. "}" end, -- 有两种读音时用第一种
  ["日语"] = function(r)
    local ja = r["日语"] == "" and "" or ("\\ja{" .. r["日语"] .. "}")
    if r["假名"] ~= "" then ja = ja .. "\\ja{（" .. r["假名"] .. "）}" end
    return ja
  end,
}
-- 按课和分组输出词表的行。fields 是逗号隔开的列名；cols=2 时左右并排两个词
function M.vocab(lesson, group, fields, cols)
  local names, items = {}, {}
  for f in (fields or "谚文,汉字,发音,日语,中文,提示"):gmatch("[^,]+") do names[#names + 1] = f end
  for _, r in ipairs(M.lex()) do
    if tonumber(r["册"]) == M.vol and r["课"] == lesson and r["分组"] == group then
      local t = {}
      for i, f in ipairs(names) do t[i] = cells[f] and cells[f](r) or r[f] end
      items[#items + 1] = table.concat(t, "&")
    end
  end
  if #items == 0 then tex.error("词库里没有 " .. lesson .. " 课 " .. group .. " 组的词") return end
  local n = math.ceil(#items / (cols or 1))
  for i = 1, n do
    local t = {}
    for k = 0, (cols or 1) - 1 do t[#t + 1] = items[i + k * n] or string.rep("&", #names - 1) end
    tex.sprint(table.concat(t, "&") .. "\\\\")
  end
end

-- 描红格：填课末剩下的版面，放不下两行就不印。letters 用空格隔开，每行两组。每组六格：范字或范词先印一遍，浅色再印一到两遍，其余空着
function M.grid(letters, title)
  local t = {}
  for w in letters:gmatch("%S+") do t[#t + 1] = w end
  local cell = 11.6
  local goal = tex.pagegoal
  local room = (goal >= 1073741823 and tex.dimen["textheight"] or goal - tex.pagetotal) / MM
  local rows = math.min(math.ceil(#t / 2), math.floor((room - 14) / cell))
  if rows < 2 then return end
  tex.sprint("\\begin{wide}\\sect[sound]{" .. title .. "}\\end{wide}")
  for i = 1, rows do
    local line = {}
    for k = 0, 1 do
      local w = t[(i - 1) * 2 + 1 + k]
      if w then
        local c = {}
        for _, u in utf8.codes(w) do c[#c + 1] = utf8.char(u) end
        local printed = #c * (#c == 1 and 3 or 6 // #c > 1 and 2 or 1)
        for j = 1, 6 do line[#line + 1] = string.format("\\kr@cell{%s}{%s}", j <= #c and "krsound" or "krslate!28", j <= printed and c[(j - 1) % #c + 1] or "") end
        if k == 0 then line[#line + 1] = "\\hskip5.8mm" end
      end
    end
    tex.sprint(luatexbase.registernumber("catcodetable@atletter"), "\\kr@row{" .. table.concat(line) .. "}")
  end
end

-- 词上方的音高线：L 低、H 高，画法和日语词典的声调线相同
function M.pitch(tones, w, h)
  local n, x, out = #tones, 0, {}
  local step = w / BP / n
  local function y(i) return h / BP + (tones:sub(i, i) == "H" and 4.0 or 1.5) end
  out[1] = string.format("q %s 0.7 w 1 j 0.6 %.2f m", pdfcolor("sound", true), y(1))
  for i = 1, n do
    x = i * step
    out[#out + 1] = string.format("%.2f %.2f l", i == n and x - 0.6 or x, y(i))
    if i < n and y(i + 1) ~= y(i) then out[#out + 1] = string.format("%.2f %.2f l", x, y(i + 1)) end
  end
  out[#out + 1] = "S Q"
  tex.sprint("\\pdfextension literal{" .. table.concat(out, " ") .. "}")
end

-- ---------- 行内标记：底色和点线在出页时画 ----------
M.markattr = luatexbase.new_attribute("krmark")
M.fullattr = luatexbase.new_attribute("krfull")
M.headattr = luatexbase.new_attribute("krhead")
M.marks = {}
function M.newmark(kind)
  M.marks[#M.marks + 1] = kind
  tex.setattribute(M.markattr, #M.marks)
end

local function draw(kind, w, size)
  w = w / BP
  if kind == "sound" then
    local y = -0.24 * size
    return string.format("q %s 1.1 w 1 J [0 2.3] 0 d %.2f %.2f m %.2f %.2f l S Q", pdfcolor("sound", true), 0.6, y, w - 0.4, y)
  elseif kind == "target" then
    return string.format("q %s %.2f %.2f %.2f %.2f re f Q", pdfcolor("grambg"), -0.6, -0.22 * size, w + 1.2, 1.17 * size)
  end
end

local function advance(n, parent)
  local id = n.id
  if id == GLYPH or id == HLIST or id == VLIST then return n.width end
  if id == GLUE then return node.effective_glue(n, parent) or n.width end
  if id == KERN or id == MKERN then return n.kern or n.width end
  if id == RULE then return n.width == RUNNING and 0 or n.width end
  if id == DISC then return n.replace and node.dimensions(n.replace) or 0 end
  if id == MATH then return n.surround end
  return 0
end

local function fontsize_of(n)
  if n.id == GLYPH then return font.getfont(n.font) and font.getfont(n.font).size / BP end
  if (n.id == HLIST or n.id == VLIST) and n.list then
    for c in node.traverse(n.list) do
      local s = fontsize_of(c)
      if s then return s end
    end
  end
end

local function draw_marks(line)
  local n = line.list
  while n do
    local v = node.get_attribute(n, M.markattr)
    if v and v > 0 and n.id ~= GLUE and n.id ~= WHATSIT then
      local w, solid, m, size = 0, 0, n, nil
      while m and node.get_attribute(m, M.markattr) == v do
        w = w + advance(m, line)
        if m.id ~= GLUE and m.id ~= WHATSIT then solid = w end
        size = size or fontsize_of(m)
        m = m.next
      end
      local code = draw(M.marks[v], solid, size or 10)
      if code then
        local lit = node.new(WHATSIT, LITERAL)
        lit.mode, lit.data = 0, code
        line.list = node.insert_before(line.list, n, lit)
      end
      n = m
    else
      n = n.next
    end
  end
end

-- ---------- 边栏 ----------
M.notes = {}
function M.note(boxnum)
  local id = #M.notes + 1
  M.notes[id] = { box = node.copy_list(tex.box[boxnum]), src = status.linenumber }
  local w = node.new(WHATSIT, USERDEF)
  w.user_id, w.type, w.value = UID, 100, id
  node.write(w)
end

local NOTEGAP = tex.sp("3pt")
-- 每段空档各自排布：先对齐正文那一行，挤不下就整体上移
local function place_notes(notes, blocks, top, bottom)
  table.sort(blocks, function(a, b) return a[1] < b[1] end)
  local free, y = {}, top
  for _, b in ipairs(blocks) do
    if b[1] - y > 8 * MM then free[#free + 1] = { y, b[1] - NOTEGAP, items = {} } end
    if b[2] > y then y = b[2] + NOTEGAP end
  end
  if bottom - y > 0 then free[#free + 1] = { y, bottom, items = {} } end
  if #free == 0 then return false end
  for _, n in ipairs(notes) do
    local best, dist
    for _, f in ipairs(free) do
      local d = (n.y < f[1]) and (f[1] - n.y) or (n.y > f[2]) and (n.y - f[2]) or 0
      if not dist or d < dist then best, dist = f, d end
    end
    best.items[#best.items + 1] = n
  end
  local ok = true
  for _, f in ipairs(free) do
    table.sort(f.items, function(a, b) return a.y < b.y or (a.y == b.y and a.id < b.id) end)
    local cur = f[1]
    for _, n in ipairs(f.items) do
      n.h = n.box.height + n.box.depth
      n.top = math.max(n.y - n.box.height, cur)
      cur = n.top + n.h + NOTEGAP
    end
    local lim = f[2]
    for i = #f.items, 1, -1 do
      local n = f.items[i]
      if n.top + n.h > lim then n.top = lim - n.h end
      lim = n.top - NOTEGAP
    end
    if f.items[1] and f.items[1].top < f[1] - MM then ok = false end
  end
  return ok
end

-- ---------- 出页检查 ----------
M.report = {}
local page = ""
local function log(kind, msg)
  M.report[#M.report + 1] = { kind = kind, page = page, msg = msg }
end

local function text_of(n, buf)
  buf = buf or {}
  for c in node.traverse(n) do
    if c.id == GLYPH then
      -- 古谚文用 HarfBuzz 排，拼出来的字形没有码位，编号在 0x10FFFF 以上
      if c.char < 0xE000 or c.char > 0xF8FF and c.char <= 0x10FFFF then buf[#buf + 1] = utf8.char(c.char) end
    elseif c.id == GLUE and c.width > 0 then
      buf[#buf + 1] = " "
    elseif (c.id == HLIST or c.id == VLIST) and c.list then
      text_of(c.list, buf)
    end
  end
  return buf
end

local function snippet(n)
  local t = chars((table.concat(text_of(n)):gsub("%s+", " ")))
  return table.concat(t, "", 1, math.min(#t, 24))
end

-- 单元格里数行：自动折行会让一格出现两个以上的 line 盒子
local function count_lines(n)
  local k = 0
  for c in node.traverse(n) do
    if c.id == HLIST and c.subtype == LINE then
      k = k + 1
    elseif (c.id == HLIST and c.subtype ~= CELL or c.id == VLIST) and c.list then
      k = k + count_lines(c.list)
    end
  end
  return k
end

-- 印刷版的插图里不能有 RGB。颜色表里的颜色这时已经是 CMYK，还是 RGB 的就是直接写进去的
local convert = luamplib.colorconverter
function luamplib.colorconverter(c)
  if M.out == "print" and #c == 3 then page = tex.count[0] log("颜色", "插图里直接写了 RGB 颜色，请改用 \\mpcolor{颜色名}") end
  return convert(c)
end

-- 颜色的开和收要配对，漏收会把后面的字全染色。一处颜色可以跨页，所以全书记一本账。
-- 第一笔是 LaTeX 在文档开头压的正文黑色，整本不收，每页结束时都应当还在最底下。
local colors, base = {}, nil
local function track_colors(head)
  for n in node.traverse(head) do
    if n.id == WHATSIT and n.subtype == COLORSTACK then
      if n.command == 1 then
        base = base or n.data
        colors[#colors + 1] = { data = n.data, page = page, node = n }
      elseif n.command == 2 then
        colors[#colors] = nil
      end
    elseif (n.id == HLIST or n.id == VLIST) and n.list then
      track_colors(n.list)
    end
  end
end

local function walk(b, x, y, st)
  if b.id == HLIST then
    if b.subtype == CELL and b.list then
      local k = count_lines(b.list)
      if k > 1 then log("折行", string.format("单元格里有 %d 行：%s", k, snippet(b.list))) end
    end
    -- 注音盒子里的字也带着标记属性，外层画过就不再画
    if not st.marked then draw_marks(b) end
    local cx = x
    for n in node.traverse(b.list) do
      if n.id == HLIST or n.id == VLIST then
        local outer = st.marked
        st.marked = outer or (node.get_attribute(n, M.markattr) or 0) > 0
        walk(n, cx, y + n.shift, st)
        st.marked = outer
      elseif n.id == GLYPH then
        -- 行首行末的全角标点只占半格，外面包着一层窄盒子，字形伸出去的半边是空白
        local narrow = b.width > 0 and n.width > b.width
        st.ink(narrow and x or cx, narrow and x + b.width or cx + n.width, y - n.height, y + n.depth, n)
      elseif n.id == RULE and n.width ~= RUNNING and n.width > 0 then
        local h = n.height == RUNNING and b.height or n.height
        local d = n.depth == RUNNING and b.depth or n.depth
        if h + d > 0 then st.ink(cx, cx + n.width, y - h, y + d, n) end
      elseif n.id == WHATSIT and n.subtype == USERDEF and n.user_id == UID then
        st.notes[#st.notes + 1] = { id = n.value, y = y, box = M.notes[n.value].box }
      end
      cx = cx + advance(n, b)
    end
  else
    local cy = y - b.height
    for n in node.traverse(b.list) do
      if n.id == HLIST or n.id == VLIST then
        local full = node.get_attribute(n, M.fullattr)
        if full and full > 0 and not st.infull then
          if st.even then n.shift = n.shift - st.offset end
          -- 右页上，内容没有伸进边栏的就不用避开
          local w = math.max(n.width, n.id == HLIST and n.list and (node.dimensions(n.list)) or 0)
          if n.height + n.depth > 0 and (st.even or w > st.tw + BP) then st.blocks[#st.blocks + 1] = { cy, cy + n.height + n.depth } end
          st.infull = true
          walk(n, x + n.shift, cy + n.height, st)
          st.infull = false
        else
          walk(n, x + n.shift, cy + n.height, st)
        end
        cy = cy + n.height + n.depth
      elseif n.id == RULE then
        local w = n.width == RUNNING and b.width or n.width
        if n.height + n.depth > 0 then st.ink(x, x + w, cy, cy + n.height + n.depth, n) end
        cy = cy + n.height + n.depth
      elseif n.id == GLUE then
        cy = cy + (node.effective_glue(n, b) or n.width)
      elseif n.id == KERN then
        cy = cy + n.kern
      elseif n.id == WHATSIT and n.subtype == USERDEF and n.user_id == UID then
        st.notes[#st.notes + 1] = { id = n.value, y = cy + 8 * BP, box = M.notes[n.value].box }
      end
    end
  end
end

local function shipout(root)
  if M.free then return true end -- 印刷参考页自己定版面，不查
  page = (M.infront and "前 " or "") .. tex.count[0]
  M.shipped(page)
  local even = tex.count[0] % 2 == 0
  local left = even and tex.dimen["evensidemargin"] or tex.dimen["oddsidemargin"]
  local top = tex.dimen["topmargin"] + tex.dimen["headheight"] + tex.dimen["headsep"]
  local bottom = top + tex.dimen["textheight"]
  local tw = tex.dimen["textwidth"]
  local offset = tex.dimen["fullw"] - tw
  local lo = even and left - offset or left
  local hi = lo + tex.dimen["fullw"]
  local last, over, lasthead = top, 0, false
  local st = { notes = {}, blocks = {}, even = even, offset = offset, tw = tw }
  function st.ink(x1, x2, y1, y2, n)
    if y2 < top or y1 > bottom + 10 * BP then return end
    if y2 > last + BP then
      last = y2
      lasthead = (node.get_attribute(n, M.headattr) or 0) > 0
    end
    local o = math.max(x2 - hi, lo - x1 - 1.5 * MM) -- 三位数的题号往左伸出 1.3 mm，不算
    if o > over then over = o end
  end
  walk(root, 0, root.height, st)
  if over > 0.3 * MM then log("超宽", string.format("内容伸出版心 %.1f mm", over / MM)) end
  if last > bottom + tex.dimen["maxdepth"] + BP then log("超高", string.format("内容伸出版心底部 %.1f mm", (last - bottom) / MM)) end
  local gap = (bottom - last) / MM
  if not M.chapter_end and gap > (M.cards and M.cardlimit or M.gaplimit) then
    log("留白", string.format("页尾空了 %.0f mm", gap))
  end
  if lasthead and not M.chapter_end then log("孤题", "标题落在页尾") end
  if #st.notes > 0 then
    if not place_notes(st.notes, st.blocks, top, bottom) then log("边栏", "旁注放不下，减少条目或换位置") end
    local nx = even and left - offset or left + tw + tex.dimen["krmarginsep"]
    table.sort(st.notes, function(a, b) return (a.top or 0) < (b.top or 0) end)
    local v = node.new(VLIST)
    v.dir = "TLT"
    local head, tail, cur = nil, nil, 0
    for _, n in ipairs(st.notes) do
      if n.top then
        local k = node.new(KERN)
        k.kern = math.floor(n.top - cur)
        n.box.shift = nx
        k.next, n.box.prev = n.box, k
        if tail then tail.next, k.prev = k, tail else head = k end
        tail = n.box
        cur = math.floor(n.top - cur) + cur + n.h
        M.notes[n.id].box = nil
      end
    end
    v.list, v.width, v.height, v.depth = head, 0, 0, 0
    root.list = node.insert_before(root.list, root.list, v)
  end
  track_colors(root.list)
  for _, c in ipairs(colors) do
    if c.node then c.text, c.node = snippet(c.node), nil end
  end
  if not colors[1] or colors[1].data ~= base then
    log("颜色", "颜色没有配对，附近的字：" .. (colors[1] and colors[1].text or "（无）"))
    colors = { { data = base, page = page } }
  end
  local used = 0
  for _, n in ipairs(st.notes) do used = used + (n.h or 0) end
  M.pages = M.pages or {}
  M.pages[#M.pages + 1] = string.format("%s\t%.0f\t%.0f\t%s", tostring(page), gap, 100 * used / (bottom - top), M.chapter_end and "课末" or "")
  return true
end
luatexbase.add_to_callback("pre_shipout_filter", shipout, "krbook.shipout")

-- ---------- 可跨页的表格：把整张表拆成一行一行 ----------
local function find_table(b)
  for n in node.traverse(b.list) do
    if n.id == VLIST then return n end
    if n.id == HLIST and n.list then
      local r = find_table(n)
      if r then return r end
    end
  end
end

-- 表头底色：在第一行内容前面垫一个矩形
function M.tablehead(boxnum, color)
  local v = find_table(tex.box[boxnum])
  for n in node.traverse(v.list) do
    if n.id == HLIST then
      local lit = node.new(WHATSIT, LITERAL)
      lit.mode = 0
      lit.data = string.format("q %s 0 %.2f %.2f %.2f re f Q", pdfcolor(color), -n.depth / BP, v.width / BP, (n.height + n.depth) / BP)
      n.list = node.insert_before(n.list, n.list, lit)
      return
    end
  end
end

-- 这一行是不是组标题（组标题后面不断页）
local function is_group(n)
  for g in node.traverse_id(GLYPH, n.list) do return (node.get_attribute(g, M.headattr) or 0) > 0 end
  for c in node.traverse(n.list) do
    if (c.id == HLIST or c.id == VLIST) and c.list then
      local r = is_group(c)
      if r ~= nil then return r end
    end
  end
end

-- 表格前面紧挨着标题时，返回标题连同空当的高度
local function after_heading()
  local h
  for n in node.traverse(tex.lists.page_head) do
    if n.id == HLIST then h = n.list and is_group(n) and n.height + n.depth or nil
    elseif n.id == VLIST or n.id == RULE then h = nil
    elseif n.id == GLUE and h then h = h + n.width end
  end
  return h
end

-- 按本页剩余高度分段，换页以后重复表头
function M.splittable(boxnum, full)
  local v = find_table(tex.box[boxnum])
  local head, body, cur = {}, {}, {}
  for n in node.traverse(v.list) do
    if n.id == HLIST or n.id == RULE then
      local c = node.copy(n)
      if c.id == RULE then
        -- 横线包进盒子，偶数页才能和表格一起左移
        if c.width == RUNNING then c.width = v.width end
        c = node.hpack(c)
        c.subtype = 0
        cur[#cur + 1] = { box = c }
      else
        cur[#cur + 1] = { box = c, row = true, group = is_group(c) }
      end
      node.set_attribute(c, M.fullattr, full)
      if #head == 0 then head, cur = cur, {} end -- 第一行是表头
    end
  end
  body = cur
  local function height(list, i, j)
    local h = 0
    for k = i or 1, j or #list do h = h + list[k].box.height + list[k].box.depth end
    return h
  end
  local function put(b, last)
    node.write(b)
    -- 行间不许断页；最后一行后面不加，否则整张表会和下一段粘在一起
    if last then return end
    local p = node.new(nid("penalty"))
    p.penalty = 10000
    node.write(p)
  end
  local hh = height(head)
  local goal = tex.pagegoal
  local room = (goal >= 1073741823) and tex.dimen["textheight"] or goal - tex.pagetotal
  local function newpage()
    local p = node.new(nid("penalty"))
    p.penalty = -10000
    node.write(p)
    room = tex.dimen["textheight"]
  end
  -- 一起放的一小块：组标题连同它的横线和下一行；最后一行连同底线
  local function chunk(i)
    while i < #body and (not body[i].row or body[i].group or (i + 1 == #body and not body[#body].row)) do i = i + 1 end
    return i
  end
  -- 本页放不下表头和两行内容，就从下一页开始，免得表头孤零零留在页尾
  local two = chunk(1)
  if two < #body then two = chunk(two + 1) end
  if room < hh + height(body, 1, two) then
    local h = after_heading()
    -- 标题后面不能断页，TeX 会自己把标题带到下一页
    if h then room = tex.dimen["textheight"] - h else newpage() end
  end
  for _, r in ipairs(head) do put(node.copy_list(r.box)) end
  room = room - hh
  local i = 1
  while i <= #body do
    local j = chunk(i)
    local h = height(body, i, j)
    if h > room then
      newpage()
      for _, r in ipairs(head) do put(node.copy_list(r.box)) end
      room = room - hh
    end
    for k = i, j do put(body[k].box, k == #body) end
    room = room - h
    i = j + 1
  end
  for _, r in ipairs(head) do node.flush_list(r.box) end
end

-- ---------- 数据表里的文字：自动套用字体 ----------
-- 谚文用韩文字体；谚文后面空一格、字数相同的汉字当作它的汉字写法，标靛蓝；
-- 「…」里是日语；[…] 里是读音；**…** 加粗
local function hangul(c) return c and (c >= 0xAC00 and c <= 0xD7A3 or c >= 0x3131 and c <= 0x318E) end
local function han(c) return c and (c >= 0x4E00 and c <= 0x9FFF or c >= 0x3400 and c <= 0x4DBF or c >= 0xF900 and c <= 0xFAFF) end
local function kana(c) return c and c >= 0x3041 and c <= 0x30FF end
local LEAD = { ["-"] = true, ["("] = true, N = true }
local JOIN = {}
for _, c in ipairs(chars(" -()/·~,.!?'‘’:：…")) do JOIN[c] = true end
local ESC = { ["%"] = "\\%", ["&"] = "\\&", ["#"] = "\\#", ["_"] = "\\_", ["$"] = "\\$", ["{"] = "\\{", ["}"] = "\\}", ["~"] = "\\string~" }
local function esc(s) return (s:gsub("[%%&#_$~]", ESC)) end
-- 语法形式。“·-”连写会粘成一团，圆点两边空开一点
local function form(s) return (esc(s):gsub("·%-", "\\kern.22em·\\kern.22em-")) end
function M.form(s) tex.sprint(form(s)) end

function M.mix(s, ko)
  ko = ko or "\\ko"
  s = s:gsub("%*%*(.-)%*%*", "\1%1\2")
  local ch, cp, out, i = chars(s), {}, {}, 1
  for k, c in ipairs(ch) do cp[k] = utf8.codepoint(c) end
  local function find(c, from)
    for k = from, #ch do if ch[k] == c then return k end end
  end
  local function put(x) out[#out + 1] = x end
  while i <= #ch do
    local c, k = ch[i], i
    while LEAD[ch[k]] and k - i < 3 do k = k + 1 end
    if c == "\1" then put("\\textbf{") i = i + 1
    elseif c == "\2" then put("}") i = i + 1
    elseif c == "「" and find("」", i) then
      local j = find("」", i)
      put("「\\ja{" .. esc(table.concat(ch, "", i + 1, j - 1)) .. "}」")
      i = j + 1
    elseif c == "[" and find("]", i) then
      local j = find("]", i)
      local t = table.concat(ch, "", i + 1, j - 1)
      put(hangul(cp[i + 1]) and "\\krpron{" .. t .. "}" or "\\ipa{" .. t .. "}")
      i = j + 1
    elseif hangul(cp[k]) then
      local last, m, open, n = k, k + 1, 0, 0
      while m <= #ch do
        if hangul(cp[m]) then last = m
        elseif not JOIN[ch[m]] or m - last > 3 then break end
        m = m + 1
      end
      local seg, first = 0, nil
      for q = i, last do
        if ch[q] == "(" then open = open + 1 elseif ch[q] == ")" then open = open - 1 end
        if ch[q] == "·" then first, seg = first or seg, 0
        elseif cp[q] >= 0xAC00 and cp[q] <= 0xD7A3 then n, seg = n + 1, seg + 1 end
      end
      if first and first == seg then n = seg end   -- “양·량 量”，一个字两种读法
      while ch[last + 1] and (ch[last + 1] == ")" and open > 0 or ch[last + 1]:find("^[%-?!]$")) do
        if ch[last + 1] == ")" then open = open - 1 end
        last = last + 1
      end
      put(ko .. "{" .. esc(table.concat(ch, "", i, last)) .. "}")
      i = last + 1
      -- 紧跟着的汉字写法
      local e = i + 1
      while han(cp[e]) do e = e + 1 end
      if n > 0 and ch[i] == " " and e - i - 1 == n then
        put("\\hskip.25em\\krhan{" .. table.concat(ch, "", i + 1, e - 1) .. "}")
        i = e
      end
    elseif han(cp[i]) and not han(cp[i - 1]) and not han(cp[i + 1]) and ch[i + 1] == " "
      and cp[i + 2] and cp[i + 2] >= 0xAC00 and cp[i + 2] <= 0xD7A3 and ch[i + 3] == "·" then
      put("\\krhan{" .. c .. "}") i = i + 1       -- “樂 락·악”这种一字多音
    elseif kana(cp[i]) then
      local j = i
      while kana(cp[j + 1]) do j = j + 1 end
      put("\\ja{" .. table.concat(ch, "", i, j) .. "}")
      i = j + 1
    else
      put(esc(c)) i = i + 1
    end
  end
  return table.concat(out)
end

-- ---------- 大纲：data/units.tsv、parts.tsv、tests.tsv、grammar.tsv ----------
M.vol = 1
local DIGITS = { "一", "二", "三", "四", "五", "六", "七", "八", "九" }
local cache = {}
local function rows(name)
  if not cache[name] then
    cache[name] = {}
    for _, r in ipairs(M.tsv(name)) do
      if tonumber(r["册"]) == M.vol then cache[name][#cache[name] + 1] = r end
    end
  end
  return cache[name]
end
local function pick(name, col, value)
  for _, r in ipairs(rows(name)) do if r[col] == value then return r end end
  tex.error(name .. " 里没有第 " .. M.vol .. " 册的 " .. value)
  return setmetatable({}, { __index = function() return "" end })
end
local function set(name, value) token.set_macro(name, value, "global") end
local function out(...) tex.print(table.concat({ ... })) end

-- ---------- 读物：data/readings.tsv 一篇一行，协议查材料台账 ----------
local function squeeze(s)
  return (s:gsub("：", ""):gsub("？", ""):gsub("！", ""):gsub("·", ""):gsub("[%s%p]", ""))
end
local ledger
-- 台账里的那一行。同一个网址登记了几篇的，再比篇名
local function source(r)
  if not ledger then
    ledger = {}
    for _, s in ipairs(M.tsv("sources.tsv")) do
      local t = ledger[s["网址"]] or {}
      t[#t + 1], ledger[s["网址"]] = s, t
    end
  end
  local t, key = ledger[r["网址"]] or {}, squeeze(r["篇名"])
  if #t == 1 then return t[1] end
  for _, s in ipairs(t) do
    if squeeze(s["篇名"]):find(key, 1, true) then return s end
  end
end
local function limited(r, what)
  local s = r["网址"] ~= "" and source(r)
  return s and s["限制"]:find(what, 1, true) ~= nil or false
end
local function readings(n)
  local t = {}
  for _, r in ipairs(rows("readings.tsv")) do
    if r["课"] == n then t[#t + 1] = r end
  end
  return t
end
-- 台账里的协议写成给读者看的名字；第二个返回值是协议全文的网址
local PLAIN = {
  { "公版", "公版" },
  { "不受保护", "法律条文和判决，不受著作权法保护" },
  { "捐赠作品", "作者捐赠给公众自由利用" },
  { "站点政策", "网站允许自由利用，要写明出处" },
  { "网站声明", "网站允许自由利用，要写明出处和作者" },
  { "著作权法第24条之2", "公共机构作品，韩国著作权法准许自由利用" },
  { "公共数据门户标", "韩国公共数据，没有使用限制" },
}
local function license(l)
  local kind, ver, place = l:match("^CC%-([%u%-]-)%-(%d%.%d)%-?(%u*)")
  if kind then
    return "CC " .. kind .. " " .. ver .. (place ~= "" and " " .. place or ""),
      "https://creativecommons.org/licenses/" .. kind:lower() .. "/" .. ver .. "/" .. (place ~= "" and place:lower() .. "/" or "")
  end
  if l:find("^CC0") then return "CC0 1.0", "https://creativecommons.org/publicdomain/zero/1.0/" end
  local k = l:match("^KOGL%-(%d)")
  if k then return "韩国公共开放许可（KOGL）第 " .. k .. " 类型" .. (k == "2" and "，不能用于商业目的" or ""), "https://www.mcst.go.kr/kor/s_open/kogl/koglType.jsp" end
  for _, x in ipairs(PLAIN) do
    if l:sub(1, #x[1]) == x[1] then return x[2] end
  end
  return (l:gsub("（.*", ""))
end

-- 镜像里的时钟是 UTC，编译日期由 build.sh 传进来
local y, m, d = (os.getenv("KR_DATE") or ""):match("^(%d+)%-(%d+)%-(%d+)$")
if y then tex.year, tex.month, tex.day = tonumber(y), tonumber(m), tonumber(d) end

local volume
function M.set_volume(v)
  M.vol, cache = v, {}
  volume = pick("volumes.tsv", "册", tostring(v))
  set("krvol", tostring(v))
  set("krvolname", volume["册名"])
  set("krvoltopic", volume["内容"])
  set("krvollevel", volume["学完的程度"])
  set("kr@hbook", "韩语DLC\\quad " .. volume["册名"])
end
function M.unitname(n) return "第 " .. n .. (M.vol == 1 and " 课" or " 单元") end
-- 测试用：临时换掉一课的标题等
function M.define_unit(n, title, sub, goal, pre)
  local u = pick("units.tsv", "课", n)
  u["标题"], u["副标题"], u["学完能做"], u["要先会"] = title, sub, goal, pre
end

-- 测试用：临时添一篇读物
function M.define_reading(n, title, lic, limit)
  local url = "https://example.org/" .. n
  source({ ["网址"] = "", ["篇名"] = "" })
  ledger[url] = { { ["网址"] = url, ["篇名"] = title, ["协议"] = lic, ["限制"] = limit, ["状态"] = "已用" } }
  table.insert(rows("readings.tsv"), { ["课"] = n, ["栏"] = "阅读", ["来源"] = "测试", ["篇名"] = title, ["做法"] = "原文", ["网址"] = url })
end

local current
local opened, credited, planned = {}, {}, {}
function M.open_unit(n)
  local u, k = pick("units.tsv", "课", n), tonumber(n)
  current = u
  opened[#opened + 1] = { n = n, page = tex.count[0] }
  M.seen_hanja, M.seen_sound = {}, {}
  -- 颜色和注音随册撤掉
  if M.vol == 1 then M.level, M.hanja = k <= 13 and 3 or 2, k <= 20 and "all" or "first"
  elseif M.vol == 2 then M.level, M.hanja = 1, k <= 7 and "first" or "hard"
  else M.level, M.hanja = 0, "none" end
  set("kr@uname", M.unitname(n))
  set("kr@uplain", M.unitname(n) .. " " .. u["标题"])
  set("kr@utitle", M.mix(u["标题"], "\\kohead"))
  set("kr@usub", M.mix(u["副标题"]))
  set("kr@ugoal", M.mix(u["学完能做"]))
  set("kr@upre", M.mix(u["要先会"]))
  set("kr@ufail", "")
end

function M.open_test(n)
  local t = pick("tests.tsv", "编号", n)
  M.level = 0
  set("kr@uname", t["标题"])
  set("kr@uplain", t["标题"])
  set("kr@utitle", M.mix(t["标题"]))
  set("kr@usub", M.mix(t["范围"]))
  set("kr@ugoal", M.mix(t["题量"]))
  set("kr@upre", M.mix(t["过关线"]))
  set("kr@ufail", M.mix(t["没过关"]))
end

local function between(name, col, p)
  local t = {}
  for _, r in ipairs(rows(name)) do
    local k = tonumber(r[col])
    if k >= tonumber(p["起"]) and k <= tonumber(p["止"]) then t[#t + 1] = r end
  end
  return t
end

local function range(p) return "第 " .. p["起"] .. "～" .. p["止"] .. (M.vol == 1 and " 课" or " 单元") end
function M.open_part(n)
  local p = pick("parts.tsv", "部", n)
  M.partstart = #(M.pages or {}) + 1 -- 从 PDF 的第几页开始
  set("kr@pname", "第" .. DIGITS[tonumber(n)] .. "部分")
  set("kr@ptitle", p["标题"])
  set("kr@pintro", M.mix(p["说明"]))
  set("kr@prange", range(p))
  set("kr@pcount", tostring(#between("units.tsv", "课", p) + #between("tests.tsv", "接在", p)))
end

-- 课文文件，不写册号就是正在编的这一册
local function unitfile(n, vol)
  vol = tonumber(vol or M.vol)
  return string.format("vol%d/%s%02d.tex", vol, vol == 1 and "l" or "u", n)
end
local function testfile(n, vol) return string.format("vol%d/t%s.tex", vol or M.vol, n) end
local exists = {}
local function written(f)
  if exists[f] == nil then exists[f] = kpse.find_file(f, "tex") ~= nil end
  return exists[f]
end

function M.units_all()
  for _, p in ipairs(rows("parts.tsv")) do
    out("\\krpart{", p["部"], "}")
    for _, u in ipairs(between("units.tsv", "课", p)) do
      local f = unitfile(u["课"])
      out(written(f) and "\\input{" .. f .. "}" or "\\krcard{" .. u["课"] .. "}")
      for _, t in ipairs(rows("tests.tsv")) do
        if t["接在"] == u["课"] then
          local g = testfile(t["编号"])
          out(written(g) and "\\input{" .. g .. "}" or "\\krtestcard{" .. t["编号"] .. "}")
        end
      end
    end
  end
end

-- 单编一课时，如果它是某一部分的第一课，也排出分部标题，版面就和整册里一样
function M.lone(n)
  for _, p in ipairs(rows("parts.tsv")) do
    if between("units.tsv", "课", p)[1]["课"] == n then out("\\krpart{", p["部"], "}") end
  end
end

-- 前言里的分册表
function M.volumes()
  for _, v in ipairs(M.tsv("volumes.tsv")) do
    tex.sprint("\\textbf{" .. v["册名"] .. "}&" .. v["内容"] .. "&" .. v["规模"] .. "&" .. v["学完的程度"] .. "\\\\")
  end
end

-- 印刷版每页的两个框，单位是 PDF 的点：带出血的整页，裁好以后的成品
function M.boxes()
  local pt = 65781.76 -- BP 取整过，这里要准
  local b, w, h = tex.dimen["krbleed"] / pt, tex.dimen["paperwidth"] / pt, tex.dimen["paperheight"] / pt
  return string.format("0 0 %.3f %.3f", w + 2 * b, h + 2 * b), string.format("%.3f %.3f %.3f %.3f", b, b, b + w, b + h)
end

-- 装成一本一本的书。volumes.tsv 的“上本”是上本的页数，空着就不分。
-- 书脊 = 页数 ÷ 2 × 每张纸的厚度 + 两层封面纸和胶的厚度，单位 mm。书脊宽度跟着纸走，封面按这两种纸各做一套：
-- 0.10 是 80 g 左右的胶版纸和日本的上質 70K；0.12 是 100 g 左右的胶版纸和製本直送的大多数书籍用纸，加 0.5 照製本直送网页上的算法
M.papers = { { sheet = 0.10, extra = 0.4 }, { sheet = 0.12, extra = 0.5 } }
local FILES = { ["1"] = "vol1", ["2"] = "vol2", ["3"] = "vol3", ["0"] = "appendix" }
function M.books(paper)
  local list = {}
  paper = M.papers[paper or 1]
  for _, v in ipairs(M.tsv("volumes.tsv")) do
    local total, half = tonumber(v["页数"]), tonumber(v["上本"])
    total = total + total % 2
    local function add(part, letter, from, to)
      local n = to - from + 1
      list[#list + 1] = { vol = v["册"], book = v["册名"], part = part, name = v["册名"] .. part, file = FILES[v["册"]] .. letter,
        from = from, pages = n, spine = math.floor((n / 2 * paper.sheet + paper.extra) * 10 + 0.5) / 10 }
    end
    if half then
      add("上", "a", 1, half)
      add("下", "b", half + 1, total)
    else
      add("", "", 1, total)
    end
  end
  return list
end
function M.halves()
  local t = {}
  for _, b in ipairs(M.books()) do if b.part == "下" then t[#t + 1] = b.book .. " PDF 的第 " .. b.from .. " 页" end end
  tex.sprint(table.concat(t, "、"))
end

-- 数据表里符合条件的行数。cond 写成“列=值,列=值”，“列=”是这一列空着；cond 空着就数全部
function M.count(name, cond)
  local want, n = {}, 0
  for col, v in cond:gmatch("([^=,]+)=([^=,]*)") do want[col] = v end
  for _, r in ipairs(M.tsv(name)) do
    local ok = true
    for col, v in pairs(want) do ok = ok and r[col] == v end
    if ok then n = n + 1 end
  end
  tex.sprint(commas(n))
end

-- 附册里的来源表：可收录 3 篇以上，或者只给网址 10 篇以上的来源
function M.ledger()
  local by, list = {}, {}
  for _, r in ipairs(M.tsv("sources.tsv")) do
    local s = by[r["来源"]]
    if not s then
      s = { name = r["来源"], ok = 0, link = 0, lic = {} }
      s.shown = s.name:gsub("^维基文库（ko.-）", "韩文维基文库"):gsub("^维基文库（zh.-）", "中文维基文库"):gsub("（.-）", function(x) return #chars(x) > 7 and "" or x end):gsub("：Korean in South Korea", "")
      by[s.name], list[#list + 1] = s, s
    end
    if r["状态"] == "可用" or r["状态"] == "已用" then s.ok = s.ok + 1
    elseif r["状态"] == "外链" then s.link = s.link + 1 end
    local l = license(r["协议"]):gsub("韩国公共开放许可（KOGL）", "KOGL "):gsub("，.*", "")
    s.lic[l] = (s.lic[l] or 0) + 1
  end
  table.sort(list, function(a, b) return a.ok > b.ok or a.ok == b.ok and (a.link > b.link or a.link == b.link and a.name < b.name) end)
  for _, s in ipairs(list) do
    if s.ok >= 3 or s.link >= 10 then
      local best
      for l, n in pairs(s.lic) do if not best or n > s.lic[best] or n == s.lic[best] and l < best then best = l end end
      tex.sprint(M.mix(s.shown) .. "&" .. M.mix(best) .. "&" .. (s.ok > 0 and s.ok or "") .. "&" .. (s.link > 0 and s.link or "") .. "\\\\")
    end
  end
end

-- 还有几课没写；第二个返回值是写好的课号
function M.unwritten()
  local n, done = 0, {}
  for _, u in ipairs(rows("units.tsv")) do
    n = n + 1
    if written(unitfile(u["课"])) then done[#done + 1] = u["课"] end
  end
  return n - #done, done
end

-- 版权页上，跟在版本日期后面
function M.progress()
  if M.unwritten() > 0 then tex.sprint("（还没写完）") end
end

-- 计划卡片
local function row(t, label, text)
  if text ~= "" then t[#t + 1] = "\\krrow{" .. label .. "}{" .. text .. "}" end
end
-- 换页时，标题下面和下一页开头都至少有两行
local function flush(t)
  for i, r in ipairs(t) do out(r, (i == 1 or i == #t - 1) and "\\nobreak" or "") end
end
local function forms(n, way)
  local t = {}
  for _, g in ipairs(rows("grammar.tsv")) do
    if g["课"] == n and (not way or g["讲法"] == way) then t[#t + 1] = "\\krform{" .. form(g["形式"]) .. "}{" .. esc(g["日语"]) .. "}" end
  end
  return table.concat(t, "\\krformsep ")
end
-- 一行篇目。同一个来源的连着写，来源只写一次
local function titles(list)
  local t, from, mark = {}, nil, ""
  for _, r in ipairs(list) do
    local own = r["做法"] == "自编"
    local who = own and "自编：" or r["来源"]
    local s = own and r["篇名"] or "《" .. r["篇名"] .. "》" .. r["选段"]
    if who ~= from then s = who .. s end
    if r["里程碑"] ~= mark and r["里程碑"] ~= "" then s = "**里程碑 " .. r["里程碑"] .. "**　" .. s end
    t[#t + 1] = (#t == 0 and "" or who == from and "、" or "；") .. s
    from, mark = who, r["里程碑"]
  end
  return M.mix(table.concat(t))
end
function M.card(n)
  local u, t = pick("units.tsv", "课", n), {}
  planned[n] = true
  row(t, "学完能做", M.mix(u["学完能做"]))
  row(t, "要先会", M.mix(u["要先会"]))
  row(t, "内容", M.mix(u["内容"]))
  if M.vol == 1 then
    row(t, "直接平移", forms(n, "平移"))
    row(t, "展开讲", forms(n, "展开"))
  else
    row(t, "语法", forms(n))
  end
  row(t, "汉字", M.mix(u["汉字线"]))
  local list = { ["精读"] = {}, ["阅读"] = {}, ["网址"] = {} }
  for _, r in ipairs(readings(n)) do table.insert(list[r["栏"]], r) end
  row(t, "精读", titles(list["精读"]))
  row(t, M.vol == 1 and "阅读" or "泛读", titles(list["阅读"]))
  row(t, "网上延伸", titles(list["网址"]))
  flush(t)
end
function M.testcard(n)
  local u, t = pick("tests.tsv", "编号", n), {}
  row(t, "题量", M.mix(u["题量"]))
  row(t, "过关", M.mix(u["过关线"]))
  row(t, "没过关", M.mix(u["没过关"]))
  flush(t)
end

-- ---------- 目录 ----------
local GRAY = "krslate!72"
local function tocrow(...) tex.print(luatexbase.registernumber("catcodetable@atletter"), table.concat({ ... })) end
function M.tocpart(n, pg)
  local p = pick("parts.tsv", "部", n)
  tocrow("\\kr@tocpart{第", DIGITS[tonumber(n)], "部分}{\\krgoto{krp", n, "}{", p["标题"], "}}{", range(p), "}")
end
function M.tocchap(title, pg)
  tocrow("\\kr@tocrow{}{\\normalfont ", title, "}{}{", pg, "}{krslate}")
end
function M.tocunit(n, pg)
  local u = pick("units.tsv", "课", n)
  local gray = written(unitfile(n)) and "black" or GRAY
  tocrow("\\kr@tocrow{", n, "}{\\krgoto{kru", n, "}{\\textbf{", M.mix(u["标题"], "\\kohead"), "}\\hskip.8em{\\fontsize{8pt}{12pt}\\selectfont ",
    M.mix(u["副标题"]), "}}}{", M.mix(u["学完能做"]), "}{", pg, "}{", gray, "}")
end
function M.toctest(n, pg)
  local t = pick("tests.tsv", "编号", n)
  tocrow("\\kr@tocrow{测}{\\krgoto{krt", n, "}{\\textbf{", M.mix(t["标题"]), "}}}{", M.mix(t["范围"]), "}{", pg, "}{", written(testfile(n)) and "black" or GRAY, "}")
end

-- ---------- 附册的索引 ----------
-- 三册合在一起，条目后面写“册-课”。三册分开印，页码每次修订都会变，课号不变
-- 韩语词典的字母顺序和 Unicode 顺序一致；单独的 ㄴ、ㄹ、ㅂ 排在同一声母的最前面
local FIRST = { [0x3131] = 0, [0x3134] = 2, [0x3137] = 3, [0x3139] = 5, [0x3141] = 6, [0x3142] = 7, [0x3145] = 9, [0x3147] = 11, [0x3148] = 12, [0x314A] = 14, [0x314B] = 15, [0x314C] = 16, [0x314D] = 17, [0x314E] = 18, [0x3161] = 11 }
local HEADS = chars("ㄱㄲㄴㄷㄸㄹㅁㅂㅃㅅㅆㅇㅈㅉㅊㅋㅌㅍㅎ")
local function sortkey(s)
  local t = {}
  for _, c in utf8.codes(s) do
    if c >= 0xAC00 and c <= 0xD7A3 then t[#t + 1] = string.format("%06d", c * 2)
    elseif FIRST[c] then t[#t + 1] = string.format("%06d", (0xAC00 + FIRST[c] * 588) * 2 - 1) end
  end
  return table.concat(t)
end
local function headof(key) return HEADS[(math.tointeger(math.ceil(tonumber(key:sub(1, 6)) / 2)) - 0xAC00) // 588 + 1] end
local function place(r)
  local at = r["册"] .. "-" .. r["课"]
  return written(unitfile(r["课"], r["册"])) and at or "{\\color{" .. GRAY .. "}" .. at .. "}"
end
-- 一条：排序用的键、印在页眉上的词、内容、册-课
local function listing(items)
  table.sort(items, function(a, b) return a.key < b.key or (a.key == b.key and a.text < b.text) end)
  local last
  for _, it in ipairs(items) do
    local h = headof(it.key)
    if h ~= last then out("\\kridxhead{", h, "}") last = h end
    out("\\kridx{", it.word, "}{", it.text, "}{", it.at or "", "}")
  end
end
M.index_columns = { w = 3, g = 2, h = 3 }
M.index = {}
function M.index.g()
  local t = {}
  for _, g in ipairs(M.tsv("grammar.tsv")) do
    local ko = form(g["形式"])
    t[#t + 1] = { key = sortkey((g["形式"]:gsub("%(으%)", ""):gsub("（.-）", ""))), word = esc(g["形式"]), text = "{\\color{krgram}\\ko{" .. ko .. "}}\\hskip.6em\\ja{" .. esc(g["日语"]) .. "}", at = place(g) }
  end
  listing(t)
end
-- 看汉字就懂的词，还有释义和汉字写法相同的词，不再写释义
function M.index.w()
  local t = {}
  for _, r in ipairs(M.lex()) do
    local text = "\\ko{" .. r["谚文"] .. "}" .. (r["汉字"] ~= "" and "\\hskip.35em\\krhan{" .. r["汉字"] .. "}" or "") .. ((r["分组"] == "A" or r["中文"] == r["汉字"]) and "" or "\\hskip.5em " .. r["中文"])
    t[#t + 1] = { key = sortkey(r["谚文"]), word = r["谚文"], text = text, at = place(r) }
  end
  listing(t)
end
function M.index.h()
  local by, t = {}, {}
  for _, r in ipairs(M.lex()) do
    local h, k = chars(r["汉字"]), chars((r["谚文"]:gsub("^%-", ""))) -- 词缀写作 -법，对字的时候去掉连字符
    for i, c in ipairs(h) do
      if k[i] and han(utf8.codepoint(c)) then
        local id = k[i] .. c
        by[id] = by[id] or { ko = k[i], han = c, words = {} }
        local w = by[id].words
        if w[#w] ~= r["谚文"] then w[#w + 1] = r["谚文"] end -- 日曜日这样的词只列一次
      end
    end
  end
  for _, v in pairs(by) do
    table.sort(v.words)
    t[#t + 1] = { key = sortkey(v.ko), word = v.ko .. " " .. v.han, text = "\\krhan{" .. v.han .. "}\\hskip.35em\\textbf{\\ko{" .. v.ko .. "}}\\hskip.8em\\ko{" .. table.concat(v.words, "\\hskip.7em plus.2em\\penalty0 ") .. "}" }
  end
  listing(t)
end
-- 索引里有没有还没写的课
function M.pending()
  for _, u in ipairs(M.tsv("units.tsv")) do
    if not written(unitfile(u["课"], u["册"])) then return true end
  end
end

-- ---------- 出处和协议 ----------
local function quote_url(u) return (u:gsub("[%%#&_]", "\\%0")) end
-- \krmore：这一课在网上还能看什么、听什么。点得开，网址印在附册
function M.more()
  for _, r in ipairs(readings(current["课"])) do
    if r["栏"] == "网址" then
      out("\\krmorerow{", quote_url(r["网址"]), "}{", M.mix(r["篇名"]), "}{", M.mix(r["来源"]), "}")
    end
  end
end

local DO = { ["原文"] = "", ["节选"] = "节选自", ["改写"] = "改写自" }
local used = {} -- 用到的协议和全文网址
-- 协议名，点开是全文。用过的记下来，附册再列一次网址
local function linkname(l)
  local name, full = license(l)
  if not full then return name end
  used[name] = full
  return "\\krhref{" .. full .. "}{" .. name .. "}"
end
function M.license(l) tex.sprint(linkname(l)) end
local function blame(msg) page = tex.count[0] log("协议", msg) end
-- 一篇怎么用的、什么协议、有什么条件。r 是 readings.tsv 的一行，s 是台账的一行
local function terms(r, s)
  -- 政策新闻网要求：链接到它的文章时，同时链接它的版权政策
  if s["网址"]:find("//[%w.]*%.korea%.kr/") then used["政策新闻网的版权政策"] = "https://www.korea.kr/guide/copyRight.do" end
  return DO[r["做法"]] or "", linkname(s["协议"]) .. (s["限制"]:find("SA") and "，这一篇连同注释和译文都按同一协议使用" or "")
end
-- \krcredit 的内容：这一篇怎么用的、什么协议、有什么条件。篇名要和 readings.tsv 里的一样
function M.credit(title)
  local hit
  for _, r in ipairs(current and readings(current["课"]) or {}) do
    if r["篇名"] == title then hit = r end
  end
  local s = hit and source(hit)
  if not s then blame("readings.tsv 或台账里没有这一篇：" .. title) end
  s, hit = s or { ["协议"] = "", ["限制"] = "", ["状态"] = "已用", ["网址"] = "" }, hit or {}
  if s["状态"] ~= "已用" then blame("台账里的状态还不是“已用”：" .. title) end
  if s["限制"]:find("ND") then blame("协议不许改动，只能给网址：" .. title) end
  if current then credited[current["课"] .. title] = true end
  local how, lic = terms(hit, s)
  set("kr@crdo", how)
  set("kr@crlic", lic)
  set("kr@crurl", quote_url(s["网址"]))
end
-- “材料出处”最后一段：用到的协议，全文在哪里
function M.licenses()
  local t = {}
  for name in pairs(used) do t[#t + 1] = name end
  table.sort(t)
  for i, name in ipairs(t) do t[i] = name .. "\\enspace\\krurl{" .. quote_url(used[name]) .. "}" end
  if #t > 0 then out("\\krlictext{", table.concat(t, "；"), "}") end
end
-- 附册的两张统计表：题材、协议，各册几篇
local function spread(groups, belong)
  local n = {}
  for _, r in ipairs(M.tsv("readings.tsv")) do
    local g = belong(r)
    for _, k in ipairs(g and { g, "合计" } or {}) do n[k .. r["册"]] = (n[k .. r["册"]] or 0) + 1 end
  end
  for _, g in ipairs(groups) do
    tex.sprint(g.text .. "&" .. (n[g.id .. 1] or "") .. "&" .. (n[g.id .. 2] or "") .. "&" .. (n[g.id .. 3] or "") .. "\\\\")
  end
end
function M.topics()
  local t = {}
  for _, c in ipairs(M.tsv("topics.tsv")) do t[#t + 1] = { id = c["类别"], text = c["类别"] .. "&" .. c["收什么"] } end
  t[#t + 1] = { id = "合计", text = "\\textbf{合计}&" }
  spread(t, function(r) return r["栏"] ~= "网址" and r["类别"] end)
end
function M.limits()
  spread({ { id = "own", text = "本书自编" }, { id = "free", text = "公版，或者只要求署名" }, { id = "SA", text = "改编稿要沿用原协议（SA）" }, { id = "NC", text = "不许商用（NC）" }, { id = "link", text = "只给网址" } },
    function(r) return r["栏"] == "网址" and "link" or r["做法"] == "自编" and "own" or limited(r, "NC") and "NC" or limited(r, "SA") and "SA" or "free" end)
end

-- 链接的开头，后面跟要显示的字和 endlink
function M.link(u)
  local target = u:gsub("[()\\\128-\255]", function(c) return string.format("%%%02X", c:byte()) end)
  tex.sprint("\\leavevmode\\pdfextension startlink attr{/Border[0 0 0]} user{/Subtype/Link/A<</Type/Action/S/URI/URI(")
  tex.sprint(-2, target)
  tex.sprint(")>>}\\relax ")
end
-- 可以点开的网址。显示时去掉 https://，编过码的韩文还原出来，斜杠和问号等后面可以换行
function M.url(u)
  u = u:gsub("\\([%%#&_])", "%1")
  -- 国立民俗博物馆不许别的网站链到条目页，链到首页也要先通知，所以只印网站名
  local nfm = u:match("^https?://([%w.]*nfm%.go%.kr)")
  if nfm then tex.sprint(nfm) return end
  M.link(u)
  local shown = u:gsub("^https?://", ""):gsub("/$", "")
  local decoded = shown:gsub("%%(%x%x)", function(h) return string.char(tonumber(h, 16)) end)
  if utf8.len(decoded) then shown = decoded end
  local first = true
  for piece in shown:gmatch("[^/?&=]+[/?&=]*") do
    if not first then tex.sprint("\\penalty100 ") end
    first = false
    for ascii, rest in piece:gmatch("([\0-\127]*)([\128-\255]*)") do
      for part, dash in ascii:gmatch("([^-]*)(-?)") do -- 网址里本来就有的连字符，尽量不在后面断开
        tex.sprint(-2, part)
        if dash ~= "" then tex.sprint("\\hbox{-}\\penalty9000 ") end
      end
      if rest ~= "" then tex.sprint((hangul(utf8.codepoint(rest)) and "\\ko{" or "{") .. rest .. "}") end
    end
  end
  tex.sprint("\\pdfextension endlink\\relax ")
end

-- ---------- 参考文献 ----------
local refs, cited = nil, {}
local gather -- 附册用，在后面定义
function M.cite(keys, quiet) -- quiet：只记下来，不印
  if not refs then
    refs = {}
    for _, r in ipairs(M.tsv("refs.tsv")) do refs[r["代号"]] = r end
  end
  local t = {}
  for k in keys:gmatch("[^,%s]+") do
    if not refs[k] then tex.error("data/refs.tsv 里没有 " .. k) return end
    cited[k] = true
    t[#t + 1] = esc(refs[k]["简称"])
  end
  if not quiet then tex.sprint(table.concat(t, "、")) end
end
function M.cited() return next(cited) ~= nil end
function M.refs()
  if M.vol == 0 then gather() end
  local t = {}
  for k in pairs(cited) do t[#t + 1] = refs[k] end
  table.sort(t, function(a, b) return a["条目"] < b["条目"] end)
  for _, r in ipairs(t) do
    local e = esc(r["条目"]):gsub("%*(.-)%*", "\\textit{%1}")
    out("\\par\\hangindent1em\\hangafter1\\noindent ", e, r["网址"] ~= "" and " \\krurl{" .. r["网址"]:gsub("[%%#&_]", "\\%0") .. "}" or "", "\\par")
  end
end

-- ---------- 附册：听力原文、测试答案、网上延伸、材料出处、参考文献 ----------
-- 都从写好的课和测试的源文件里取，编附册时不用先编三册
local back
function gather()
  if back then return back end
  back = { scripts = {}, keys = {}, origins = {}, links = {} }
  local saved, volumes = M.vol, {}
  for _, v in ipairs(M.tsv("volumes.tsv")) do volumes[tonumber(v["册"])] = v["册名"] end
  for v = 1, #volumes do
    M.vol, cache = v, {}
    local function scan(f, name, lesson)
      local s = ("\n" .. readfile(f)):gsub("\n%s*%%[^\n]*", "")
      for keys in s:gmatch("\\krcite%s*(%b{})") do M.cite(keys:sub(2, -2), true) end
      for body in s:gmatch("\\begin{krscript}(.-)\\end{krscript}") do back.scripts[#back.scripts + 1] = { name = volumes[v] .. "　" .. name, body = body } end
      for body in s:gmatch("\\begin{krtestkey}(.-)\\end{krtestkey}") do back.keys[#back.keys + 1] = { name = volumes[v] .. "　" .. name, body = body } end
      local at = 1
      while at do
        local a, b = s:find("\\krcredit%s*{", at), s:find("\\begin{krorigin}", at, true)
        if a and (not b or a < b) then
          local title, who, stop = s:match("^\\krcredit%s*(%b{})%s*(%b{})()", a)
          for _, r in ipairs(readings(lesson)) do
            local src = "{" .. r["篇名"] .. "}" == title and source(r)
            if src then
              local how, lic = terms(r, src)
              back.origins[#back.origins + 1] = { name = volumes[v] .. name, body = how .. who:sub(2, -2) .. "。" .. lic .. "。\\krurl{" .. quote_url(src["网址"]) .. "}" }
            end
          end
          at = stop
        elseif b then
          local body, stop = s:match("^\\begin{krorigin}(.-)\\end{krorigin}()", b)
          back.origins[#back.origins + 1] = { name = volumes[v] .. name, body = body }
          at = stop
        else at = nil end
      end
    end
    for _, u in ipairs(rows("units.tsv")) do
      local n = u["课"]
      if written(unitfile(n)) then
        scan(unitfile(n), M.unitname(n), n)
        for _, r in ipairs(readings(n)) do
          if r["栏"] == "网址" then back.links[#back.links + 1] = { name = volumes[v] .. M.unitname(n), row = r } end
        end
      end
      for _, t in ipairs(rows("tests.tsv")) do
        if t["接在"] == n and written(testfile(t["编号"])) then scan(testfile(t["编号"]), t["标题"]) end
      end
    end
  end
  for f in readfile("appendix/book.tex"):gmatch("\\input{(appendix/.-)}") do -- 附册自己引的文献，有的章排在文献表后面
    for keys in readfile(f .. ".tex"):gmatch("\\krcite%s*(%b{})") do M.cite(keys:sub(2, -2), true) end
  end
  M.vol, cache = saved, {}
  return back
end
local function lines(s)
  local t = {}
  s = s:gsub("^%s+", "")
  for l in (s .. "\n"):gmatch("(.-)\n") do t[#t + 1] = l end
  tex.print(t)
end
local function collected(list, env)
  for _, k in ipairs(list) do
    out("\\krlistroom\\subsect{", k.name, "}\\begin{", env, "}")
    lines(k.body)
    out("\\end{", env, "}")
  end
end
function M.scripts() collected(gather().scripts, "krtracks") end
function M.keys() collected(gather().keys, "krkeylist") end
function M.links()
  for _, l in ipairs(gather().links) do
    local r = l.row
    out("\\krlinkrow{", l.name, "}{", M.mix(r["篇名"]), "}{", r["词节"] ~= "" and "\\hskip.4em " .. commas(r["词节"]) .. " 词节" or "", "}{", M.mix(r["来源"]), "}{", quote_url(r["网址"]), "}")
  end
end
function M.origins()
  local t = gather().origins
  for _, o in ipairs(t) do
    if o.body:find("Tatoeba") then out("\\krtatoeba") break end
  end
  for _, o in ipairs(t) do
    out("\\kroriginrow{", o.name, "}{%")
    lines(o.body)
    out("}")
  end
  M.licenses()
end

-- ---------- 整册的 PDF 信息 ----------
function M.front_done() M.infront, M.frontpages = false, #(M.pages or {}) end
function M.pagelabels()
  return M.frontpages and string.format("/PageLabels<</Nums[0<</S/r>>%d<</S/D>>]>>", M.frontpages) or ""
end
function M.title()
  return "韩语DLC " .. (volume and volume["册名"] or "") .. (current and not M.frontpages and " " .. M.unitname(current["课"]) or "")
end

-- ---------- 查重复 ----------
-- 前言和凡例讲过的事，课文里不再讲；一课里的说明，别的课不照抄。
-- 选色、校对这类编写上的事只写在文档和附册里，前言、凡例和课文里都不讲。
-- 只比中文，韩文、日文、题目、答案、标题、表内小标题和书名都不算
local SKIP = { ko = 1, kold = 1, hm = 2, ja = 1, krhan = 1, ipa = 1, ipaof = 1, krpron = 1, kohead = 1, krword = 1, kry = 3, kryomi = 3, pitch = 2, krlist = 1, krsign = 3,
  g = 1, gform = 2, gphrase = 3, side = 1, grammar = 2, ex = 2, exok = 2, exno = 2, question = 1, questionkeep = 1, choices = 4, sect = 1, subsect = 1,
  krgroup = 1, vocab = 2, krcredit = 2, krurl = 1, krcite = 1, writegrid = 2, lesson = 1, krtest = 1, krchapter = 1 }
local BLOCKS = { "mplibcode", "krtext", "original", "krold", "krhanmun", "krcode", "krorigin", "krscript", "krtestkey", "krsmall", "kranswers" }
local STOP, PASS = {}, {}
for _, c in ipairs(chars("。；！？")) do STOP[c] = true end
for _, c in ipairs(chars(" 　，、：“”‘’（）")) do PASS[c] = true end
local function blank(s) return "|" .. s:gsub("[^\n]", "") end
-- 把源码拆成句子。han 是这一句里的汉字，隔着别的东西的地方记“|”
local function sentences(src, file)
  src = ("\n" .. src):gsub("([^\\])%%[^\n]*", "%1")
  for _, e in ipairs(BLOCKS) do src = src:gsub("\\begin{" .. e .. "}.-\\end{" .. e .. "}", blank) end
  src = src:gsub("(\\%a+)%b[]", "%1"):gsub("(\\%a+)%b[]", "%1")
  for cmd, n in pairs(SKIP) do src = src:gsub("\\" .. cmd .. string.rep("%s*%b{}", n), blank) end
  src = src:gsub("《.-》", "|"):gsub("\\\\", "。"):gsub("&", "。"):gsub("\\%a+%*?", ""):gsub("[{}]", "")
  local t, cur, line, newline = {}, nil, 0, false
  local function flush()
    if cur and #cur.han > 0 then t[#t + 1] = cur end
    cur = nil
  end
  for _, u in utf8.codes(src) do
    local c = utf8.char(u)
    if u == 10 then
      line = line + 1
      if newline then flush() end
      newline = true
    elseif STOP[c] then flush()
    elseif u ~= 32 then
      newline = false
      cur = cur or { file = file, line = line, raw = {}, han = {} }
      cur.raw[#cur.raw + 1] = c
      if han(u) then cur.han[#cur.han + 1] = c
      elseif not PASS[c] and cur.han[#cur.han] ~= "|" then cur.han[#cur.han + 1] = "|" end
    end
  end
  flush()
  return t
end
-- 依次取出一句里连着的 n 个汉字，f 返回真就停
local function grams(s, n, f)
  local run = 0
  for i, c in ipairs(s.han) do
    run = c == "|" and 0 or run + 1
    if run >= n and f(table.concat(s.han, "", i - n + 1, i)) then return end
  end
end
-- 正在编的课：源文件，和它开始时已经出了几页
local sources, shipped = {}, {}
local function short(f) return f:match("[^/]+/[^/]+$") or f end
function M.shipped(p)
  local f, line = status.filename, status.linenumber
  shipped[#shipped + 1] = { file = short(f), line = reading.file == f and math.max(line, reading.line) or line, page = p }
end
function M.watch() sources[#sources + 1] = { file = short(status.filename), from = #shipped + 1 } end
-- 源文件的某一行大约排在哪一页
local function page_of(src, line)
  for i = src.from, #shipped do
    if shipped[i].file ~= src.file or shipped[i].line >= line then return shipped[i].page end
  end
  return page
end
M.compare = {} -- 除了各课，还要和哪些文件比，自测用
function M.repeats()
  local said = {} -- 前言和凡例里连着的 8 个字
  local function learn(f, name)
    for _, s in ipairs(sentences(readfile(f), f)) do grams(s, 8, function(g) said[g] = said[g] or name end) end
  end
  local topics = M.tsv("said.tsv")
  local function report(s, src, why)
    page = src and page_of(src, s.line) or "？"
    log("重复", string.format("%s 第 %d 行：%s（%s）", s.file, s.line, table.concat(s.raw, "", 1, math.min(#s.raw, 40)), why))
    s.hit = true
  end
  local function against_front(s, src)
    local text = table.concat(s.han)
    for _, r in ipairs(topics) do
      if src or r["讲过的地方"] == "文档和附册" then
        for w in (r["说法"] .. "、"):gmatch("(.-)、") do
          if not s.hit and text:find(w, 1, true) then report(s, src, r["讲过的地方"] .. "讲过") end
        end
      end
    end
    if not s.hit then
      grams(s, 8, function(g)
        if said[g] then report(s, src, said[g] .. "里有“" .. g .. "”") end
        return s.hit
      end)
    end
  end
  -- 编整册时，前言、凡例、分部说明和大纲也查
  local function review(f, text)
    for _, s in ipairs(M.frontpages and sentences(text or readfile(f), f) or {}) do against_front(s) end
  end
  review("front/guide.tex")
  learn("front/guide.tex", "凡例")
  review("front/preface.tex")
  learn("front/preface.tex", "前言")
  for _, r in ipairs(rows("parts.tsv")) do review("data/parts.tsv", r["说明"]) end
  for _, r in ipairs(rows("units.tsv")) do review("data/units.tsv", r["内容"]) end
  local mine, order = {}, {} -- 正在编的课里连着的 10 个字，去别的课里找
  for i, src in ipairs(sources) do
    order[src.file] = i
    for _, s in ipairs(sentences(readfile(src.file), src.file)) do
      s.src = src
      against_front(s, src)
      if not s.hit then grams(s, 10, function(g) mine[g] = mine[g] or {} table.insert(mine[g], s) end) end
    end
  end
  if next(mine) then
    local files = {}
    for _, u in ipairs(M.tsv("units.tsv")) do files[#files + 1] = unitfile(u["课"], u["册"]) end
    for _, t in ipairs(M.tsv("tests.tsv")) do files[#files + 1] = testfile(t["编号"], t["册"]) end
    for _, f in ipairs(M.compare) do files[#files + 1] = f end
    for _, f in ipairs(files) do
      for _, o in ipairs(written(f) and sentences(readfile(f), f) or {}) do
        grams(o, 10, function(g)
          for _, s in ipairs(mine[g] or {}) do
            -- 两课都在这一册里，只报后面的一课
            if not s.hit and s.file ~= f and (order[f] or 0) < order[s.file] then report(s, s.src, string.format("和 %s 第 %d 行一样", f, o.line)) end
          end
        end)
      end
    end
  end
end

-- ---------- 结束时写检查报告 ----------
function M.finish()
  local f = io.open(tex.jobname .. ".layout.tsv", "w")
  f:write("页\t页尾空白mm\t边栏用量%\t备注\n", table.concat(M.pages or {}, "\n"), "\n")
  f:close()
  if colors[2] then
    M.report[#M.report + 1] = { kind = "颜色", page = colors[2].page, msg = "颜色没有收回，从这里开始：" .. (colors[2].text or "") }
  end
  for _, u in ipairs(opened) do
    page = u.page
    for _, r in ipairs(planned[u.n] and {} or readings(u.n)) do
      if r["做法"] ~= "自编" and r["栏"] ~= "网址" and not credited[u.n .. r["篇名"]] then log("协议", M.unitname(u.n) .. "没有写这一篇的出处：" .. r["篇名"]) end
    end
  end
  M.repeats()
  -- 书脊和封面的尺寸按 volumes.tsv 里的页数算，和实际对不上就报
  if M.frontpages then
    local total, half = #M.pages - (M.padded or 0), tonumber(volume["上本"])
    page = total
    if total ~= tonumber(volume["页数"]) then log("页数", "volumes.tsv 里写的是 " .. volume["页数"] .. " 页") end
    if half and M.partstart ~= half + 1 then log("页数", "第二部分从第 " .. M.partstart .. " 页开始，volumes.tsv 的“上本”应为 " .. M.partstart - 1) end
  end
  local n = {}
  for _, r in ipairs(M.report) do
    n[r.kind] = (n[r.kind] or 0) + 1
    texio.write_nl("term and log", string.format("KRCHECK\t%s\t第 %s 页\t%s", r.kind, tostring(r.page), r.msg))
  end
  local s = {}
  for _, k in ipairs({ "折行", "留白", "超宽", "超高", "孤题", "边栏", "颜色", "协议", "重复", "页数" }) do s[#s + 1] = k .. " " .. (n[k] or 0) end
  texio.write_nl("term and log", "KRSUMMARY\t" .. table.concat(s, "\t") .. "\n")
end

return M
