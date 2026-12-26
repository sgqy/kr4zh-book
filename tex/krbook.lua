-- 《韩语DLC》版式的 Lua 部分：韩文标记、注音、颜色、边栏排布、出页检查
local M = {
  out = "screen",      -- screen 彩色屏幕版 / print 彩色印刷版 / mono 单色印刷版
  level = 3,           -- 颜色用量：3 最多，0 只剩标题
  hanja = "all",       -- 汉字注音：all 全注 / first 首次出现 / hard 只注猜不出的 / none 不注
  gaplimit = 20,       -- 章内页尾留白上限，单位 mm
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

-- ---------- 颜色 ----------
M.colors = {}
local function pdfcolor(name, stroke)
  local c = M.colors[name]
  if M.out == "print" then
    return string.format("%.3f %.3f %.3f %.3f %s", c.cmyk[1], c.cmyk[2], c.cmyk[3], c.cmyk[4], stroke and "K" or "k")
  elseif M.out == "mono" then
    return string.format("%.3f %s", c.gray, stroke and "G" or "g")
  end
  return string.format("%.3f %.3f %.3f %s", c.rgb[1], c.rgb[2], c.rgb[3], stroke and "RG" or "rg")
end

function M.setup_colors(out)
  M.out = out
  for _, r in ipairs(M.tsv("colors.tsv")) do
    local c = { rgb = {}, cmyk = {} }
    for h in r["屏幕RGB"]:gmatch("%x%x") do c.rgb[#c.rgb + 1] = tonumber(h, 16) / 255 end
    for v in r["印刷CMYK"]:gmatch("[%d.]+") do c.cmyk[#c.cmyk + 1] = tonumber(v) / 100 end
    c.gray = 1 - tonumber(r["单色K"]) / 100
    M.colors[r["名称"]] = c
    local model, spec
    if out == "print" then
      model, spec = "cmyk", table.concat(c.cmyk, ",")
    elseif out == "mono" then
      model, spec = "gray", tostring(c.gray)
    else
      model, spec = "HTML", r["屏幕RGB"]
    end
    tex.sprint(string.format("\\definecolor{kr%s}{%s}{%s}", r["名称"], model, spec))
  end
end

-- ---------- 韩文标记 ----------
-- {한글|漢字}      上方注汉字；{한글|漢字|!} 表示猜不出的词，hard 模式也注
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

function M.plain(s)
  s = s:gsub("%[([^%[%]=]-)=[^%[%]=]-%]", "%1")
  s = s:gsub("{([^{}|]+)|[^{}]-}", "%1")
  return (s:gsub("<<(.-)>>", "%1"):gsub("<(.-)>", "%1"))
end

function M.markup(s)
  -- 边栏生词自带读音，同一个词就不再单独出读音提示
  for w in s:gmatch("\\g%s*{([^{}]*)}") do
    local r = M.lex()[w]
    if r and r["发音"] ~= "" then M.seen_sound[w .. r["发音"]] = true end
  end
  s = s:gsub("%[([^%[%]=]-)=([^%[%]=]-)%]", function(a, b)
    return "\\krsound{" .. a .. "}{" .. M.plain(a) .. "}{" .. b .. "}"
  end)
  s = s:gsub("{([^{}|]+)|([^{}|]+)|?(!?)}", ruby)
  s = s:gsub("<<(.-)>>", "\\krtarget{%1}")
  return (s:gsub("<(.-)>", "\\krgram{%1}"))
end

function M.K(s) tex.sprint(M.markup(s)) end

-- 课末重读：去掉汉字、标记和边栏，只留谚文
M.texts = {}
local MARGIN = { g = 1, side = 1, gform = 2, gphrase = 3, sidenote = 2, sidewarn = 2 }
function M.bare(s)
  s = M.plain(s)
  for cmd, n in pairs(MARGIN) do s = s:gsub("\\" .. cmd .. "%s*" .. string.rep("%b{}%s*", n), " ") end
  return s
end
function M.again(name)
  if not M.texts[name] then tex.error("没有存过这篇课文：" .. name) return end
  tex.sprint(M.bare(M.texts[name]))
end

-- 数词节：按空白切开纯谚文，只数含谚文、汉字、数字或字母的片段
function M.words(s)
  local n = 0
  s = M.bare(s):gsub("\\say%s*%b{}", " "):gsub("\\par", " "):gsub("\\%a+%s*%b{}", " "):gsub("\\%a+", " ")
  for w in s:gmatch("%S+") do
    if w:find("[%w\234-\237]") then n = n + 1 end
  end
  return n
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
local lexicon
function M.lex()
  if not lexicon then
    lexicon = {}
    for _, r in ipairs(M.tsv("lexicon.tsv")) do
      lexicon[#lexicon + 1] = r
      lexicon[r["谚文"]] = r
    end
  end
  return lexicon
end

-- 边栏生词：谚文、汉字、实际发音（和拼写不同才写）、中文、日语
function M.gloss(word)
  local r = M.lex()[word]
  if not r then tex.error("词库里没有：" .. word) return end
  local han = r["汉字"] ~= "" and ("\\,\\krhan{" .. r["汉字"] .. "}") or ""
  local pron = r["发音"] ~= "" and ("\\krpron{" .. r["发音"] .. "}") or ""
  tex.sprint(string.format("\\krglossline{\\ko{%s}%s%s}{%s}{%s}", r["谚文"], han, pron, r["中文"], r["日语"]))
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
    if r["课"] == lesson and r["分组"] == group then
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
  tex.sprint("\\sect[sound]{" .. title .. "}")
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
    if M.out == "mono" then
      return string.format("q %s 0.6 w 0 %.2f m %.2f %.2f l S Q", pdfcolor("gram", true), -0.2 * size, w, -0.2 * size)
    end
    return string.format("q %s %.2f %.2f %.2f %.2f re f Q", pdfcolor("grambg"), -0.6, -0.22 * size, w + 1.2, 1.17 * size)
  elseif kind == "gram" and M.out == "mono" then
    return string.format("q %s 0.35 w 0 %.2f m %.2f %.2f l S Q", pdfcolor("gram", true), -0.2 * size, w, -0.2 * size)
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
local page = 0
local function log(kind, msg)
  M.report[#M.report + 1] = { kind = kind, page = page, msg = msg }
end

local function text_of(n, buf)
  buf = buf or {}
  for c in node.traverse(n) do
    if c.id == GLYPH then
      if c.char < 0xE000 or c.char > 0xF8FF then buf[#buf + 1] = utf8.char(c.char) end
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
          if n.height + n.depth > 0 then st.blocks[#st.blocks + 1] = { cy, cy + n.height + n.depth } end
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
  page = tex.count["c@page"] or tex.count[0]
  local even = tex.count[0] % 2 == 0 and M.out ~= "screen"
  local left = even and tex.dimen["evensidemargin"] or tex.dimen["oddsidemargin"]
  local top = tex.dimen["topmargin"] + tex.dimen["headheight"] + tex.dimen["headsep"]
  local bottom = top + tex.dimen["textheight"]
  local tw = tex.dimen["textwidth"]
  local offset = tex.dimen["fullw"] - tw
  local lo = even and left - offset or left
  local hi = lo + tex.dimen["fullw"]
  local last, over, lasthead = top, 0, false
  local st = { notes = {}, blocks = {}, even = even, offset = offset }
  function st.ink(x1, x2, y1, y2, n)
    if y2 < top or y1 > bottom + 10 * BP then return end
    if y2 > last + BP then
      last = y2
      lasthead = (node.get_attribute(n, M.headattr) or 0) > 0
    end
    local o = math.max(x2 - hi, lo - x1)
    if o > over then over = o end
  end
  walk(root, 0, root.height, st)
  if over > 0.3 * MM then log("超宽", string.format("内容伸出版心 %.1f mm", over / MM)) end
  if last > bottom + tex.dimen["maxdepth"] + BP then log("超高", string.format("内容伸出版心底部 %.1f mm", (last - bottom) / MM)) end
  local gap = (bottom - last) / MM
  if not M.chapter_end and gap > M.gaplimit then
    log("留白", string.format("页尾空了 %.0f mm", gap))
  end
  if lasthead and not M.chapter_end then log("孤题", "标题落在页尾") end
  if #st.notes > 0 then
    if not place_notes(st.notes, st.blocks, top, bottom) then log("边栏", "旁注放不下，减少条目或换位置") end
    local nx = even and left - offset or left + tw + tex.dimen["krmarginsep"]
    table.sort(st.notes, function(a, b) return (a.top or 0) < (b.top or 0) end)
    local v = node.new(VLIST)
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
      -- 表头：上横线、表头行、下横线
      if head ~= nil and #head == 0 and #cur == 3 then head, cur = cur, {} end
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
  -- 本页连表头带两行都放不下，就从下一页开始
  if room < hh + height(body, 1, math.min(#body, 2)) then newpage() end
  for _, r in ipairs(head) do put(node.copy_list(r.box)) end
  room = room - hh
  local i = 1
  while i <= #body do
    -- 一起放的一小块：组标题连同它的横线和下一行；最后一行连同底线
    local j = i
    while j < #body and (not body[j].row or body[j].group or (j + 1 == #body and not body[#body].row)) do j = j + 1 end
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

-- ---------- 结束时写检查报告 ----------
function M.finish()
  local f = io.open(tex.jobname .. ".layout.tsv", "w")
  f:write("页\t页尾空白mm\t边栏用量%\t备注\n", table.concat(M.pages or {}, "\n"), "\n")
  f:close()
  if colors[2] then
    M.report[#M.report + 1] = { kind = "颜色", page = colors[2].page, msg = "颜色没有收回，从这里开始：" .. (colors[2].text or "") }
  end
  local n = {}
  for _, r in ipairs(M.report) do
    n[r.kind] = (n[r.kind] or 0) + 1
    texio.write_nl("term and log", string.format("KRCHECK\t%s\t第 %s 页\t%s", r.kind, tostring(r.page), r.msg))
  end
  local s = {}
  for _, k in ipairs({ "折行", "留白", "超宽", "超高", "孤题", "边栏", "颜色" }) do s[#s + 1] = k .. " " .. (n[k] or 0) end
  texio.write_nl("term and log", "KRSUMMARY\t" .. table.concat(s, "\t") .. "\n")
end

return M
