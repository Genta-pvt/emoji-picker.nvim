-- lua/emoji-picker/data.lua を、unicode/ の公式データと tools/diff.lua(公式からの差分)から作る。
-- 作り直す: リポジトリの一番上で nvim --headless -u NONE -i NONE -l tools/build-data.lua
-- tests/smoke.lua は、ここで作った中身が今の data.lua と同じかを確かめる。
-- どの絵文字を入れるかの決まりは、tools/diff.lua の先頭に書いてある。
local root = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h:h")
local FE0F = "\239\184\143" -- 異体字セレクタ U+FE0F の UTF-8

local M = {}

local function read(path)
  local f = assert(io.open(root .. "/" .. path, "rb"))
  local s = f:read("*a")
  f:close()
  return s
end

-- emoji-test.txt の行を、並びのまま返す。{ emoji, status, version, group, subgroup, cps(数) }
local function parse_test(text)
  local list, group, subgroup = {}, nil, nil
  for l in text:gmatch("[^\n]+") do
    group = l:match("^# group: (.-)%s*$") or group
    subgroup = l:match("^# subgroup: (.-)%s*$") or subgroup
    local cps, status, emoji, version = l:match("^([%x ]-)%s*;%s*(%S+)%s*#%s*(%S+)%s+E(%d+%.%d+)")
    if cps then
      list[#list + 1] = {
        emoji = emoji,
        status = status,
        version = tonumber(version),
        group = group,
        subgroup = subgroup,
        cps = #vim.split(vim.trim(cps), " +"),
      }
    end
  end
  return list
end

local function unescape(s)
  return (s:gsub("&quot;", '"'):gsub("&apos;", "'"):gsub("&lt;", "<"):gsub("&gt;", ">"):gsub("&amp;", "&"))
end

-- cldr-ja.xml の注釈。{ [絵文字] = { name = tts, keywords = { ... } } }
local function parse_cldr(text)
  local ann = {}
  for cp, tts, body in text:gmatch('<annotation cp="([^"]+)"( ?[^>]*)>([^<]*)</annotation>') do
    cp = unescape(cp)
    ann[cp] = ann[cp] or {}
    if tts:find('type="tts"', 1, true) then
      ann[cp].name = unescape(body)
    else
      ann[cp].keywords = vim.tbl_map(vim.trim, vim.split(unescape(body), "|", { plain = true }))
    end
  end
  return ann
end

-- diff の 1 行ずつを確かめる。どの行も n 列で、最後の列(理由、yomi では読んだ言葉)が空でない。
-- key(r) が同じ行が 2 回あれば止める。
local function check_rows(rows, what, n, key)
  local seen = {}
  for _, r in ipairs(rows) do
    local k = key(r)
    assert(#r == n and r[n] ~= "", ("%s の行は %d 列で、最後の列(理由)が要る: %s"):format(what, n, tostring(r[1])))
    assert(not seen[k], what .. " に 2 回ある: " .. k)
    seen[k] = true
  end
end

-- 絵文字から行への表にする。
local function by_emoji(rows, what, n)
  check_rows(rows, what, n, function(r) return r[1] end)
  local t = {}
  for _, r in ipairs(rows) do
    t[r[1]] = r
  end
  return t
end

-- 絵文字を選び、カテゴリに分けて、data.lua と同じ形の表を返す。
-- items の各行は { 絵文字, 名前, キーワード, 読み(なければ nil), subgroup = ... }。
-- diff を渡さなければ tools/diff.lua を読む(テストは壊した表を渡して、止まることを確かめる)。
function M.collect(diff)
  diff = diff or dofile(root .. "/tools/diff.lua")
  local ann = parse_cldr(read("unicode/cldr-ja.xml"))
  local add, remove = by_emoji(diff.add, "add", 2), by_emoji(diff.remove, "remove", 2)
  local rename = by_emoji(diff.rename, "rename", 3)
  check_rows(diff.yomi, "yomi", 3, function(r) return r[1] .. " " .. r[2] end)
  local yomi = {}
  for _, r in ipairs(diff.yomi) do
    yomi[r[1]] = yomi[r[1]] or {}
    table.insert(yomi[r[1]], r)
  end

  local cats, index = {}, {}
  for i, name in ipairs(diff.order) do
    cats[i] = { name = name, items = {} }
    index[name] = cats[i]
  end

  -- added / removed: 差分の表の行が、決まりを本当に変えたか(使われない行を見つけるため)。
  local seen, added, removed, nameless, unread, same = {}, {}, {}, {}, {}, {}
  for _, e in ipairs(parse_test(read("unicode/emoji-test.txt"))) do
    local pick = e.status == "fully-qualified" and e.cps == 1 and e.version <= diff.max_version
    if pick and remove[e.emoji] then
      pick = false
      removed[e.emoji] = true
    end
    if not pick and add[e.emoji] then
      pick = true
      added[e.emoji] = true
    end
    -- CLDR の cp からは U+FE0F が抜いてある(add に U+FE0F 付きで書いたとき)。
    local a = ann[e.emoji] or ann[(e.emoji:gsub(FE0F, ""))]
    if pick and not (a and a.name) then
      nameless[#nameless + 1] = e.emoji
      pick = false
    end
    if pick then
      assert(not seen[e.emoji], "2 回選んだ: " .. e.emoji)
      seen[e.emoji] = true
      local cat = diff.category[e.subgroup] or diff.category[e.group]
      assert(cat and index[cat], "カテゴリが決まらない: " .. e.subgroup)
      local name = rename[e.emoji] and rename[e.emoji][2] or a.name
      if name == a.name and rename[e.emoji] then
        same[#same + 1] = e.emoji
      end
      local keywords = {}
      for _, k in ipairs(a.keywords or {}) do
        if k ~= name then
          keywords[#keywords + 1] = k
        end
      end
      -- 言い換えたときも、CLDR の名前で探せるようキーワードに残す。
      if name ~= a.name and not vim.tbl_contains(keywords, a.name) then
        table.insert(keywords, 1, a.name)
      end
      local readings
      for _, r in ipairs(yomi[e.emoji] or {}) do
        -- 読みの 3 つ目は「どの公式の言葉の読みか」。その言葉が名前かキーワードにあることを確かめる。
        if not (r[3] == a.name or vim.tbl_contains(a.keywords or {}, r[3])) then
          unread[#unread + 1] = r[1] .. " " .. r[3]
        end
        readings = readings or {}
        readings[#readings + 1] = r[2]
      end
      table.insert(index[cat].items, { e.emoji, name, keywords, readings, subgroup = e.subgroup })
    end
  end

  -- 名前のないものは決めようがないので止める(diff.remove に足すか、CLDR を確かめる)。
  assert(#nameless == 0, "CLDR に名前がない: " .. table.concat(nameless, " "))
  assert(#unread == 0, "yomi の元の言葉が CLDR にない: " .. table.concat(unread, ", "))
  assert(#same == 0, "rename の新しい名前が CLDR と同じ: " .. table.concat(same, " "))
  -- 差分の表に、使われなかった行(打ち間違い、公式データから消えたもの、決まりどおりで要らないもの)がないか。
  for what, t in pairs({ rename = rename, yomi = yomi }) do
    for emoji in pairs(t) do
      assert(seen[emoji], what .. " の行が使われていない: " .. emoji)
    end
  end
  for emoji in pairs(add) do
    assert(added[emoji], "add の行が使われていない(決まりでもう入るか、emoji-test.txt にない): " .. emoji)
  end
  for emoji in pairs(remove) do
    assert(removed[emoji], "remove の行が使われていない(決まりで入らないもの): " .. emoji)
  end
  return cats
end

local function quote(s)
  return '"' .. s:gsub("\\", "\\\\"):gsub('"', '\\"') .. '"'
end

local function list(t)
  return "{ " .. table.concat(vim.tbl_map(quote, t), ", ") .. " }"
end

local HEADER = [[
-- 絵文字の一覧。tools/build-data.lua が作る。手で直さず、tools/diff.lua(公式からの差分)を直して作り直す。
--
-- 出どころ: Unicode CLDR release-49 の日本語の注釈(名前とキーワード)と、
-- Unicode Emoji 18.0 の emoji-test.txt(どの絵文字を入れるか、並び)。
-- Copyright © 1991-2026 Unicode, Inc. Unicode License v3(unicode/LICENSE.txt)。
--
-- カテゴリごとに { 絵文字, 名前, キーワード, 読み } を並べる。
-- 名前(画面に出す)は CLDR の type="tts"(diff.lua で言い換えたものを除く)、キーワードは CLDR のもの。
-- 読みは CLDR にないので、こちらで付けた(diff.lua の yomi)。ないものは書かない。
-- どの絵文字を入れるかの決まりは tools/diff.lua の先頭にある。
]]

-- data.lua の中身(文字列)を作る。
function M.build()
  local out = { HEADER .. "return {" }
  for _, c in ipairs(M.collect()) do
    out[#out + 1] = "  {"
    out[#out + 1] = "    name = " .. quote(c.name) .. ","
    out[#out + 1] = "    items = {"
    local subgroup
    for _, item in ipairs(c.items) do
      if item.subgroup ~= subgroup then
        subgroup = item.subgroup
        out[#out + 1] = "      -- " .. subgroup
      end
      local fields = { quote(item[1]), quote(item[2]), list(item[3]) }
      if item[4] then
        fields[4] = list(item[4])
      end
      out[#out + 1] = "      { " .. table.concat(fields, ", ") .. " },"
    end
    out[#out + 1] = "    },"
    out[#out + 1] = "  },"
  end
  out[#out + 1] = "}"
  return table.concat(out, "\n") .. "\n"
end

M.path = root .. "/lua/emoji-picker/data.lua"

-- nvim -l で動かしたときだけ書き出す(テストから dofile したときは書かない)。
if arg and arg[0] and arg[0]:find("build%-data%.lua$") then
  local f = assert(io.open(M.path, "wb"))
  f:write(M.build())
  f:close()
  local n = 0
  for _, c in ipairs(M.collect()) do
    n = n + #c.items
  end
  io.stdout:write(("data.lua を書いた: %d 個\n"):format(n))
end

return M
