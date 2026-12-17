-- 画面なしで動かす簡単なテスト。
-- 実行: nvim --headless -u NONE -i NONE --cmd "set rtp^=." -c "luafile tests/smoke.lua"
--
-- キーは feedkeys で送り、1 手ごとに Neovim に処理を返す(defer_fn)。
-- 一気に実行すると、挿入モードの出入りや vim.schedule が人の操作と同じ順に起きないため。
-- 履歴は tests/tmp に保存し、玄汰の stdpath('data') には書かない。
local history_path = vim.fn.fnamemodify("tests/tmp/history.json", ":p")
vim.g.emoji_picker_history_path = history_path

vim.cmd("runtime plugin/emoji-picker.lua")
vim.keymap.set("i", "<F2>", require("emoji-picker").open)

local function out(s)
  io.stdout:write(s .. "\n")
end

local function line()
  return vim.api.nvim_buf_get_lines(0, 0, 1, false)[1]
end

local failed = 0
local function check(name, got, want)
  if got == want then
    out("ok   " .. name)
  else
    failed = failed + 1
    out(("FAIL %s: got %q, want %q"):format(name, tostring(got), tostring(want)))
  end
end

-- ピッカーの窓の n 行目。1 行目がカテゴリの見出し、3 行目が絵文字の 1 行目。
-- 検索の欄にいるときも読めるよう、2 行以上ある浮いた窓(= ピッカー)を探して読む。
local function picker(n)
  for _, win in ipairs(vim.api.nvim_list_wins()) do
    if vim.api.nvim_win_get_config(win).relative ~= "" and vim.api.nvim_win_get_height(win) > 1 then
      return vim.api.nvim_buf_get_lines(vim.api.nvim_win_get_buf(win), n - 1, n, false)[1]
    end
  end
end

-- ピッカーの窓の最後の行(選んでいる絵文字の名前)と、窓の高さ。
local function picker_last()
  for _, win in ipairs(vim.api.nvim_list_wins()) do
    if vim.api.nvim_win_get_config(win).relative ~= "" and vim.api.nvim_win_get_height(win) > 1 then
      local lines = vim.api.nvim_buf_get_lines(vim.api.nvim_win_get_buf(win), 0, -1, false)
      return lines[#lines], vim.api.nvim_win_get_height(win)
    end
  end
end

-- 履歴も前の言葉もないときの見出し。
local TABS = "[顔] 人  動物  自然  食べ物  旅行  活動  物  記号 "

-- data.lua のカテゴリ cat の、r 行目の絵文字を窓と同じ形で並べたもの。
local function row_of(cat, r)
  local items, parts = require("emoji-picker.data")[cat].items, {}
  for i = (r - 1) * 8 + 1, math.min(r * 8, #items) do
    parts[#parts + 1] = " " .. items[i][1] .. " "
  end
  return table.concat(parts)
end

-- 増やす前の 64 個。玄汰の history.json に入っているので、消さずに残す。
local OLD = "😀😂😊😍🤔😴😭😅😇🥳😎🙄😱🤗😤😌"
  .. "🐱🐶🐰🐻🐼🦊🐸🐧🐢🐙🦉🐝🐳🦔🐟🐉"
  .. "🍙🍣🍜🍛🍱🍡🍵🍺🍰🍩🍎🍓🍞🥟🍦🍕"
  .. "✨🔥💡✅❌⭐🎉💯👍👀🙏💪📝📚🚀⏰"

-- 検索の欄(1 行の浮いた窓)にいるか。
local function in_search()
  local win = vim.api.nvim_get_current_win()
  return vim.api.nvim_win_get_config(win).relative ~= "" and vim.api.nvim_win_get_height(win) == 1
end

-- 履歴ファイルを JSON として読む。読めなければ空の表。
local function history_file()
  local f = io.open(history_path, "r")
  if not f then
    return {}
  end
  local ok, h = pcall(vim.json.decode, f:read("*a"))
  f:close()
  return ok and h or {}
end

-- 保存できないときの警告を受け取るため、vim.notify を一時的に差し替える。
local notify, warned = vim.notify, nil

local function write_history(text)
  local f = assert(io.open(history_path, "w"))
  f:write(text)
  f:close()
end

-- 1 手 = 文字列ならキー入力、関数なら確認や準備。
local function set(text, col)
  return function()
    vim.api.nvim_buf_set_lines(0, 0, -1, false, { text })
    vim.api.nvim_win_set_cursor(0, { 1, col })
  end
end
-- 履歴を消す。先頭に「よく使う」が出ない、元の並びで確かめたいときに使う。
local function forget()
  return function() os.remove(history_path) end
end
local function esc()
  return "<Esc>"
end

-- data.lua の i 番目のカテゴリの j 番目の { 絵文字, 名前, ... }。期待する値を data.lua から取るときに使う。
local function item(i, j)
  return require("emoji-picker.data")[i].items[j]
end

local steps = {
  -- data.lua は tools/build-data.lua で unicode/ と tools/diff.lua から作ったもののまま(手で直していない)。
  function()
    local build = dofile("tools/build-data.lua")
    local f = assert(io.open(build.path, "rb"))
    -- git が改行を CRLF にして取り出しても比べられるよう、改行をそろえる。
    local now = f:read("*a"):gsub("\r\n", "\n")
    f:close()
    check("data: 作り直すと今の data.lua と同じ", build.build() == now, true)
  end,

  -- 差分の表が壊れていたら、作るときに止まる。change で tools/diff.lua の表を壊し、エラーに want が入るか。
  function()
    local build = dofile("tools/build-data.lua")
    local function stops(name, want, change)
      local diff = dofile("tools/diff.lua")
      change(diff)
      local ok, err = pcall(build.collect, diff)
      check("diff: " .. name, not ok and tostring(err):find(want, 1, true) ~= nil or tostring(err), true)
    end
    stops("理由のない行", "最後の列(理由)が要る", function(d) d.remove[1] = { "🔟" } end)
    stops("2 回ある読み", "yomi に 2 回ある", function(d) table.insert(d.yomi, d.yomi[1]) end)
    stops("決まりで入るものを add", "add の行が使われていない", function(d) table.insert(d.add, { "😀", "x" }) end)
    stops("決まりで入らないものを remove", "remove の行が使われていない", function(d) table.insert(d.remove, { "🦤", "x" }) end)
    stops("CLDR にない言葉の読み", "yomi の元の言葉が CLDR にない", function(d) table.insert(d.yomi, { "😀", "あ", "ない言葉" }) end)
    stops("CLDR と同じ名前に言い換え", "rename の新しい名前が CLDR と同じ", function(d) d.rename = { { "😀", item(1, 1)[2], "x" } } end)
    stops("名前のない 🔟 を外さない", "CLDR に名前がない: 🔟", function(d) d.remove = {} end)

    -- 言い換えても、CLDR の名前はキーワードに残る。
    local diff = dofile("tools/diff.lua")
    diff.rename = { { "😀", "てすと", "x" } }
    local first = build.collect(diff)[1].items[1]
    check("diff: 言い換えた名前", first[2], "てすと")
    check("diff: CLDR の名前はキーワードに残る", vim.tbl_contains(first[3], item(1, 1)[2]), true)
  end,

  -- data.lua: 1000 個以上。同じ絵文字、同じ名前が 2 回出ない(キーワードは絵文字どうしで重なってよい)。
  -- どれも 1 文字(異体字セレクタや ZWJ を含まない)で幅 2、名前がある。読みはひらがな(と数字)だけ。
  -- 増やす前の 64 個は残る。
  function()
    local emojis, names, n = {}, {}, 0
    local dup_emoji, dup_name, bad, bad_yomi = {}, {}, {}, {}
    for _, c in ipairs(require("emoji-picker.data")) do
      for _, it in ipairs(c.items) do
        local e = it[1]
        n = n + 1
        if emojis[e] then
          dup_emoji[#dup_emoji + 1] = e
        end
        emojis[e] = true
        if vim.fn.strchars(e) ~= 1 or vim.fn.strdisplaywidth(e) ~= 2 or (it[2] or "") == "" then
          bad[#bad + 1] = e
        end
        if names[it[2]] then
          dup_name[#dup_name + 1] = it[2]
        end
        names[it[2]] = true
        for _, y in ipairs(it[4] or {}) do
          if vim.fn.match(y, "^[ぁ-ゖー0-9]\\+$") ~= 0 then
            bad_yomi[#bad_yomi + 1] = y
          end
        end
      end
    end
    out(("     data.lua は %d 個"):format(n))
    check("data: 1000 個以上", n >= 1000, true)
    check("data: 同じ絵文字がない", table.concat(dup_emoji, " "), "")
    check("data: 同じ名前がない", table.concat(dup_name, " "), "")
    check("data: 1 文字で幅 2、名前がある", table.concat(bad, " "), "")
    check("data: 読みはひらがな", table.concat(bad_yomi, " "), "")
    local lost = {}
    for _, e in ipairs(vim.fn.split(OLD, "\\zs")) do
      if not emojis[e] then
        lost[#lost + 1] = e
      end
    end
    check("data: 増やす前の 64 個が残る", table.concat(lost, " "), "")
  end,

  -- ノーマルモード: カーソルの後ろに入る。<Tab> 2 回で動物、l で 2 つ目。
  forget(),
  set("ab", 0),
  ":EmojiPick<CR>",
  function() check("窓が開く", #vim.api.nvim_list_wins(), 2) end,
  "<Tab><Tab>l<CR>",
  function()
    check("ノーマルモードで挿入", line(), "a" .. item(3, 2)[1] .. "b")
    check("窓が閉じる", #vim.api.nvim_list_wins(), 1)
  end,

  -- キャンセル: 何も変わらない。
  set("ab", 0),
  ":EmojiPick<CR>",
  "q",
  function() check("q でキャンセル", line(), "ab") end,

  -- 挿入モード・行末: 末尾に入り、挿入モードが続く。
  forget(),
  set("hi", 0),
  "A<F2>",
  "<CR>",
  function() check("挿入モードに戻る", vim.api.nvim_get_mode().mode, "i") end,
  "!",
  function() check("挿入モード・行末", line(), "hi😀!") end,
  esc(),

  -- 挿入モード・行の途中: カーソル位置に入り、その直後から打てる。j で 2 行目の先頭(9 番目)。
  forget(),
  set("ac", 0),
  "a<F2>",
  "j<CR>",
  "b",
  function() check("挿入モード・行の途中", line(), "a" .. item(1, 9)[1] .. "bc") end,
  esc(),

  -- 挿入モードでキャンセル: 同じ位置から打ち続けられる。
  set("ac", 0),
  "a<F2>",
  "<Esc>",
  "b",
  function() check("挿入モードでキャンセル", line(), "abc") end,
  esc(),

  -- 既定の Alt+e: 設定しなくても挿入モードで開き、入れた後も打ち続けられる。
  forget(),
  set("ac", 0),
  "a<M-e>",
  function() check("Alt+e で開く", #vim.api.nvim_list_wins(), 2) end,
  "<CR>",
  function() check("Alt+e の後も挿入モード", vim.api.nvim_get_mode().mode, "i") end,
  "b",
  function() check("Alt+e で入れて打ち続ける", line(), "a😀bc") end,
  esc(),

  -- ノーマルモードの Alt+e: カーソルの後ろに入り、閉じた後もノーマルモードのまま。
  forget(),
  set("ab", 0),
  "<M-e>",
  function() check("ノーマルモードで Alt+e で開く", #vim.api.nvim_list_wins(), 2) end,
  "<CR>",
  function()
    check("ノーマルモードの Alt+e で入れる", line(), "a😀b")
    check("ノーマルモードの Alt+e の後もノーマルモード", vim.api.nvim_get_mode().mode, "n")
  end,
  set("ab", 0),
  "<M-e>",
  "q",
  function()
    check("ノーマルモードの Alt+e でキャンセル", line(), "ab")
    check("キャンセルの後もノーマルモード", vim.api.nvim_get_mode().mode, "n")
  end,
  -- ビジュアル(選択モードも)とオペレータ待ちには割り当てない。
  function()
    check("ビジュアルモードには割り当てない", vim.fn.maparg("<M-e>", "v"), "")
    check("オペレータ待ちには割り当てない", vim.fn.maparg("<M-e>", "o"), "")
  end,

  -- 6 行より多いカテゴリ(顔は 18 行)は、窓の中で上下に送る。窓の高さは変わらない。
  -- 窓の行: 1 見出し、2 ▲、3〜8 絵文字、9 ▼、10 名前。
  forget(),
  set("", 0),
  ":EmojiPick<CR>",
  function()
    check("送る: 窓の高さは絵文字 6 行分", select(2, picker_last()), 10)
    check("送る: 窓の幅は見出しに合わせる", vim.api.nvim_win_get_width(0), 50)
    check("送る: 上には隠れていない", picker(2), "")
    check("送る: 下に続きがある", picker(9), " ▼")
  end,
  "jjjjj",
  function() check("送る: 窓の中で動く間は送らない", picker(3), row_of(1, 1)) end,
  "j",
  function()
    check("送る: 7 行目に動くと 1 行送る", picker(3), row_of(1, 2))
    check("送る: 上に隠れた印", picker(2), " ▲")
    check("送る: 途中では下の印も出る", picker(9), " ▼")
    check("送る: 選んでいる絵文字の名前", picker_last(), " " .. require("emoji-picker.data")[1].items[49][2])
  end,
  "kkkkk",
  function() check("送る: 上へ動いても窓の中なら送らない", picker(3), row_of(1, 2)) end,
  "k",
  function()
    check("送る: 上へ戻る", picker(3), row_of(1, 1))
    check("送る: 上に隠れた印が消える", picker(2), "")
  end,
  ("j"):rep(30),
  function()
    local items = require("emoji-picker.data")[1].items
    check("送る: 最後の行まで", picker(8), row_of(1, math.ceil(#items / 8)))
    check("送る: 最後の行では下の印がない", picker(9), "")
    check("送る: 最後の絵文字", picker_last(), " " .. items[#items][2])
  end,
  -- 最後の行が埋まりきらないカテゴリ(記号)でも、最後まで送れる。
  "<S-Tab>" .. ("j"):rep(30),
  function()
    local items = require("emoji-picker.data")[9].items
    check("送る: 記号の最後の行(埋まりきらない)", picker(8), row_of(9, math.ceil(#items / 8)))
    check("送る: 記号の最後の絵文字", picker_last(), " " .. items[#items][2])
  end,
  "<Tab>",
  "<Tab>",
  function()
    check("送る: Tab で次のカテゴリの先頭から", picker(3), row_of(2, 1))
    check("送る: Tab の後は上に隠れていない", picker(2), "")
  end,
  "<S-Tab>jjjjjj/ねこ",
  function() check("送る: 送った後でも探せる", vim.startswith(picker(3), " 🐈 "), true) end,
  "<Esc><Esc>",
  function() check("送る: 探すのをやめると先頭から", picker(3), row_of(1, 1)) end,
  "q",
  -- 6 行に満たないカテゴリ(ここでは 1 個だけの「よく使う」)は今までどおり。印も出ない。
  function() write_history('{"🐱":{"count":1,"last":1}}') end,
  ":EmojiPick<CR>",
  function()
    check("送る: 少ないカテゴリは印なし", picker(2) .. "|" .. picker(4), "|")
    check("送る: 窓の高さは同じ", select(2, picker_last()), 10)
  end,
  "q",
  forget(),

  -- 検索: / で欄が開き、打つと名前に合う絵文字だけが出る。skkeleton がなくてもエラーにならない。
  forget(),
  set("ab", 0),
  ":EmojiPick<CR>",
  "/",
  function()
    check("検索: / で欄に移る", in_search(), true)
    check("検索: 欄では挿入モード", vim.api.nvim_get_mode().mode, "i")
    check("検索: 打つ前は今までどおり", picker(1), TABS)
  end,
  -- 名前がそのもの(🐈 ネコ)、キーワードがそのもの(🐱 ネコの顔)、読みの一部(😿 ないているねこ)の順。
  "ねこ",
  function()
    check("検索: 合う数", picker(2), " 3 件")
    check("検索: 名前、キーワード、一部の順", picker(3), " 🐈  🐱  😿 ")
    check("検索: 名前も出る", picker(5), " ネコ")
  end,
  "<BS><BS>",
  function() check("検索: 消すと元に戻る", picker(1), TABS) end,
  "ネコ",
  function() check("検索: カタカナでも当たる", picker(3), " 🐈  🐱  😿 ") end,
  "<CR>",
  function()
    check("検索: <CR> で先頭を入れる", line(), "a🐈b")
    check("検索: 窓がすべて閉じる", #vim.api.nvim_list_wins(), 1)
    check("検索: ノーマルモードに戻る", vim.api.nvim_get_mode().mode, "n")
  end,

  -- カテゴリをまたいで探し、<Esc> でピッカーに戻って hjkl で選ぶ。挿入モードは続く。
  -- キーワードがそのもの(パン)の 🍞 食パン 🥐 🥖 🥨 🥯 🥪 が先、あとは data.lua の順で、
  -- 人の 👊(キーワードにパンチ)が食べ物の 🥞 パンケーキより先。
  forget(),
  set("", 0),
  "i<F2>",
  "/パン",
  function()
    check("検索: そのものを先に、カテゴリをまたぐ", picker(3), " 🍞  🥐  🥖  🥨  🥯  🥪  👊  🤛 ")
    check("検索: 見つかった数", picker(2), " 19 件中 16 件")
  end,
  "<Esc>",
  function()
    check("検索: <Esc> でピッカーに戻る", in_search(), false)
    check("検索: 欄は残る", #vim.api.nvim_list_wins(), 3)
  end,
  "<Tab>",
  function() check("検索: 絞り込み中は Tab で切り替えない", vim.startswith(picker(3), " 🍞  🥐 "), true) end,
  "l<CR>",
  "x",
  function() check("検索: 選んで入れ、打ち続ける", line(), "🥐x") end,
  esc(),

  -- カードの例: 「あめ」(読み)でも「雨」(キーワード)でも 🌧 が先頭に出る。
  -- あめは 🍬 のキーワードにもあるが、自然が食べ物より前。
  set("", 0),
  ":EmojiPick<CR>",
  "/あめ",
  function() check("検索: あめ(🍬、アメフトより先)", vim.startswith(picker(3), " 🌧  🍬 "), true) end,
  "<BS><BS>雨",
  function() check("検索: 雨", vim.startswith(picker(3), " 🌧 "), true) end,
  "<Esc>q",

  -- ピッカーで <Esc> を押すと絞り込みをやめ、もう一度で閉じる。
  forget(),
  set("", 0),
  ":EmojiPick<CR>",
  "/ねこ",
  "<Esc>",
  "<Esc>",
  function()
    check("検索: <Esc> で絞り込みをやめる", picker(1), TABS)
    check("検索: 欄が閉じる", #vim.api.nvim_list_wins(), 2)
  end,
  "<Tab>",
  function() check("検索: やめた後は Tab が効く", vim.startswith(picker(1), " 顔 [人]"), true) end,
  "<Esc>",
  function() check("検索: 2 回目の <Esc> で閉じる", #vim.api.nvim_list_wins(), 1) end,

  -- 見つからないときの <CR> は何も入れず、ピッカーに戻る。
  set("", 0),
  ":EmojiPick<CR>",
  "/ぬぬ",
  function() check("検索: 見つからない", picker(2), " 見つかりません") end,
  "<CR>",
  function()
    check("検索: 見つからなければ入れない", line(), "")
    check("検索: ピッカーに戻る", in_search(), false)
  end,
  "/",
  function() check("検索: 欄に改行が残らない", vim.api.nvim_buf_get_lines(0, 0, -1, false)[2], nil) end,
  "<BS><BS>寿司",
  function() check("検索: 漢字のキーワード", picker(3), " 🍣 ") end,
  "<BS><BS>▼寿司",
  function() check("検索: skkeleton の変換の印は除く", picker(3), " 🍣 ") end,
  "<BS>",
  "<BS><BS>",
  "<BS>１００",
  function() check("検索: 全角の数字", picker(3), " 💯 ") end,
  "<Esc>q",
  function() check("検索: q で閉じる", #vim.api.nvim_list_wins(), 1) end,

  -- 見つかるのは 16 個まで。数が決まるよう、data.lua にない言葉の絵文字を最後のカテゴリに一時的に足す。
  -- 「てすと」を 17 個、その後ろに「てす」を 1 個。
  set("", 0),
  function()
    local data = require("emoji-picker.data")
    local items = data[#data].items
    for _ = 1, 17 do
      items[#items + 1] = { "🧪", "てすと" }
    end
    items[#items + 1] = { "🧫", "てす" }
  end,
  ":EmojiPick<CR>",
  "/てすと",
  function()
    check("検索: 16 個まで", picker(5), "")
    check("検索: 全部の数も出す", picker(2), " 17 件中 16 件")
  end,
  -- 「てす」がそのものの 🧫 は data.lua の順では 18 番目だが、先頭に出る。
  "<BS>",
  function()
    check("検索: 名前がそのものは 17 番目より後ろでも先頭", vim.startswith(picker(3), " 🧫 "), true)
    check("検索: 名前がそのものも数える", picker(2), " 18 件中 16 件")
  end,
  "<Esc>q",
  function()
    local data = require("emoji-picker.data")
    for _ = 1, 18 do
      table.remove(data[#data].items)
    end
  end,

  -- 何も打たずに <CR> なら入れずにピッカーに戻り、選んでいた位置もそのまま。欄が開いている間は Tab も効かない。
  set("", 0),
  ":EmojiPick<CR>",
  "l/",
  "<CR>",
  function()
    local origin = vim.api.nvim_win_get_buf(vim.api.nvim_list_wins()[1])
    check("検索: 空の <CR> では入れない", vim.api.nvim_buf_get_lines(origin, 0, 1, false)[1], "")
    check("検索: 空の <CR> でピッカーに戻る", in_search(), false)
    check("検索: 選んでいた位置のまま", picker_last(), " " .. item(1, 2)[2])
  end,
  "<Tab>",
  function() check("検索: 欄が開いている間は Tab で切り替えない", picker_last(), " " .. item(1, 2)[2]) end,
  "<Esc>q",

  -- 欄から別の窓に移ったら、すべて閉じ、挿入モードも抜ける。
  set("", 0),
  ":EmojiPick<CR>",
  "/",
  function() vim.api.nvim_set_current_win(vim.api.nvim_list_wins()[1]) end,
  function()
    check("検索: 外に出たら閉じる", #vim.api.nvim_list_wins(), 1)
    check("検索: 外に出たら挿入モードを抜ける", vim.api.nvim_get_mode().mode, "n")
  end,

  -- 前の言葉: カーソルより前に名前があれば、先頭に「前の言葉」が増え、そこから始まる。
  forget(),
  set("おにぎり食べた", 0),
  "A<F2>",
  function()
    check("前の言葉から始まる", vim.startswith(picker(1), "[前の言葉]"), true)
    check("前の言葉に合う絵文字", picker(3), " 🍙 ")
  end,
  "<CR>",
  function() check("前の言葉から入れる", line(), "おにぎり食べた🍙") end,
  esc(),

  -- 何も一致しなければ、今までどおりの見た目。
  forget(),
  set("今日は月曜", 0),
  "A<F2>",
  function() check("一致しなければ今までどおり", picker(1), TABS) end,
  "<Esc>",
  esc(),

  -- 複数一致したら、カーソルに近いものが先。
  set("ネコとイヌ", 0),
  "A<F2>",
  function() check("近いものが先", picker(3), " 🐕  🐈 ") end,
  "<Esc>",
  esc(),

  -- ノーマルモード: カーソルの文字まで見る(その後ろに入るから)。カーソルより後ろは見ない。
  set("弁当", 3), -- 「当」の上
  ":EmojiPick<CR>",
  function() check("漢字の名前・カーソルの文字まで見る", picker(3), " 🍱 ") end,
  "q",
  set("ねこ", 0), -- 「ね」の上
  ":EmojiPick<CR>",
  function() check("カーソルより後ろは見ない", vim.startswith(picker(1), "[顔]"), true) end,
  "q",
  set("あいぬ", 0),
  "a<F2>", -- 「あ」の後ろから打つ
  function() check("挿入モードもカーソルより後ろは見ない", vim.startswith(picker(1), "[顔]"), true) end,
  "<Esc>",
  esc(),

  -- 前の行は見ない。
  function()
    vim.api.nvim_buf_set_lines(0, 0, -1, false, { "ねこ", "" })
    vim.api.nvim_win_set_cursor(0, { 2, 0 })
  end,
  ":EmojiPick<CR>",
  function() check("前の行は見ない", vim.startswith(picker(1), "[顔]"), true) end,
  "q",

  -- 名前を含むが別の意味の言葉では出ない。
  set("食べたことがある日本の", 0),
  "A<F2>",
  function() check("「たこと」「日本」では出ない", vim.startswith(picker(1), "[顔]"), true) end,
  "<Esc>",
  esc(),

  -- 名前が、ふだんの文によく出る言葉に当たらない(レビューで挙がったもの)。
  -- ひらがなの「しかし」「確かに」「くださる」はカタカナの名前(シカ、カニ、サル)に、小文字の英字は CD や MD に当てない。
  set("レベルを重ねてクリックした基本の対象をビルドしてサイトにプリントした専門家が確かめたあくまで電波"
    .. "しかし確かにくださるいかがとらない README.md を cd で", 0),
  "A<F2>",
  -- 当たってしまったら、何が出たかが分かるよう絵文字の行を出す。
  function() check("ふだんの言葉では出ない", picker(1) == TABS or picker(3), true) end,
  "<Esc>",
  esc(),

  -- 同じ名前に 2 回当たっても 1 個。1 文字の名前(目、家 など)とキーワード(湯飲み のキーワードの お茶)では出ない。
  set("ネコとネコ", 0),
  "A<F2>",
  function() check("2 回当たっても 1 個", picker(3), " 🐈 ") end,
  "<Esc>",
  esc(),
  set("目で家のお茶", 0),
  "A<F2>",
  function() check("1 文字の名前とキーワードでは出ない", picker(1) == TABS or picker(3), true) end,
  "<Esc>",
  esc(),

  -- 出すのは 16 個まで。動物の先頭 16 個などが当たり、いちばん前のおにぎりは外れる。
  function()
    local words = { "おにぎり" }
    for i, item in ipairs(require("emoji-picker.data")[3].items) do
      if i <= 16 then
        words[#words + 1] = item[2]
      end
    end
    vim.api.nvim_buf_set_lines(0, 0, -1, false, { table.concat(words, "、") })
    vim.api.nvim_win_set_cursor(0, { 1, 0 })
  end,
  "A<F2>",
  function()
    check("前の言葉も 16 個まで", picker(5), "")
    check("遠いものから外れる", (picker(3) .. picker(4)):find("🍙", 1, true), nil)
    check("いちばん近いものが先頭", picker(6), " " .. item(3, 16)[2])
  end,
  "<Esc>",
  esc(),

  -- よく使う: 履歴が空なら出ず、今までどおり顔から始まる。
  forget(),
  set("", 0),
  ":EmojiPick<CR>",
  function() check("履歴なしは顔から", vim.startswith(picker(1), "[顔]"), true) end,
  "q",

  -- 動物の 1 つ目を 2 回、食べ物の 1 つ目を 1 回、動物の 2 つ目を 1 回使う。
  -- 1 回使うと先頭に「よく使う」が増えるので、2 回目からは Tab が 1 回多い。
  ":EmojiPick<CR>",
  "<Tab><Tab><CR>", -- 顔 → 人 → 動物の 1 つ目
  ":EmojiPick<CR>",
  function() check("使うと「よく使う」から始まる", vim.startswith(picker(1), "[よく使う]"), true) end,
  "<CR>", -- よく使うの先頭 = 動物の 1 つ目
  ":EmojiPick<CR>",
  "<S-Tab><S-Tab><S-Tab><S-Tab><S-Tab><CR>", -- よく使う → 記号 → 物 → 活動 → 旅行 → 食べ物の 1 つ目
  ":EmojiPick<CR>",
  "<Tab><Tab><Tab>l<CR>", -- よく使う → 顔 → 人 → 動物の 2 つ目
  function()
    check("4 回とも入る", line(), item(3, 1)[1] .. item(3, 1)[1] .. item(5, 1)[1] .. item(3, 2)[1])
  end,

  -- 回数の多い順。同じ回数なら最近使ったほうが先。
  ":EmojiPick<CR>",
  function()
    check("回数順・同数は新しい順", picker(3), (" %s  %s  %s "):format(item(3, 1)[1], item(3, 2)[1], item(5, 1)[1]))
    check("名前も出る", picker(5), " " .. item(3, 1)[2])
  end,
  "<Tab>",
  -- 見出しが窓の幅(50)に入りきらないので、今のカテゴリの前後だけを出し、隠れた側に < > を付ける。
  function() check("Tab で顔へ", picker(1), " よく使う [顔] 人  動物  自然  食べ物  旅行 >") end,
  "<S-Tab><S-Tab>",
  function() check("S-Tab は記号に回り込む", picker(1), "< 人  動物  自然  食べ物  旅行  活動  物 [記号]") end,
  "q",

  -- 再起動しても覚えている: ファイルに残っていて、読み込み直しても同じ並びになる。
  function()
    check("ファイルに回数が残る", (history_file()[item(3, 1)[1]] or {}).count, 2)
    for name in pairs(package.loaded) do
      if name:find("^emoji%-picker") then
        package.loaded[name] = nil
      end
    end
    vim.keymap.set("i", "<F2>", require("emoji-picker").open)
  end,
  ":EmojiPick<CR>",
  function()
    check("読み込み直しても覚えている", picker(3), (" %s  %s  %s "):format(item(3, 1)[1], item(3, 2)[1], item(5, 1)[1]))
  end,
  "q",

  -- 前の言葉とよく使うが両方あれば、前の言葉が先。Tab の動きは今までどおり。
  set("イヌ", 3), -- 「ヌ」の上
  ":EmojiPick<CR>",
  function()
    check("前の言葉、よく使うの順", picker(1), "[前の言葉] よく使う  顔  人  動物  自然  食べ物 >")
    check("前の言葉はイヌだけ", picker(3), " 🐕 ")
  end,
  "<Tab>",
  function()
    check("Tab でよく使うへ", picker(3), (" %s  %s  %s "):format(item(3, 1)[1], item(3, 2)[1], item(5, 1)[1]))
  end,
  "<S-Tab><S-Tab>",
  function() check("S-Tab で記号に回り込む", vim.endswith(picker(1), "[記号]"), true) end,
  "q",

  -- 挿入モードで使っても記録される。
  set("", 0),
  "i<F2>",
  "<CR>",
  esc(),
  function() check("挿入モードでも記録", (history_file()[item(3, 1)[1]] or {}).count, 3) end,

  -- skkeleton: 開く前のモードに戻る。tests/fake の偽物(窓を離れると無効になる)で確かめる。
  -- 本物での確かめは tests/skkeleton.lua。
  function()
    -- :p だと末尾に \ が付き、runtimepath から autoload が見つからない。
    vim.opt.rtp:prepend(vim.fn.fnamemodify("tests/fake", ":p:h"))
    -- 先に読み込んで「窓を離れると無効」を効かせる。でないと、何もしなくても通ってしまう。
    vim.cmd("runtime autoload/skkeleton.vim")
    check("skkeleton: 偽物が読み込まれた", vim.fn.exists("#fake_skk"), 1)
    vim.g.fake_skk = "kata"
    vim.api.nvim_buf_set_lines(0, 0, -1, false, { "" })
  end,
  "i<F2>",
  "<CR>",
  function() check("skkeleton: カタカナに戻る", vim.g.fake_skk, "kata") end,
  esc(),
  function() vim.g.fake_skk = "hira" end,
  "a<F2>",
  "<Esc>",
  function() check("skkeleton: キャンセルでもひらがなに戻る", vim.g.fake_skk, "hira") end,
  esc(),
  function() vim.g.fake_skk = "" end,
  "a<F2>",
  "<CR>",
  function() check("skkeleton: 無効なら無効のまま", vim.g.fake_skk, "") end,
  esc(),
  -- 検索の欄では skkeleton を有効にし、打ちかけのローマ字は除いて探す。閉じたら開く前のモードに戻る。
  function()
    vim.g.fake_skk = "kata"
    vim.api.nvim_buf_set_lines(0, 0, -1, false, { "" })
  end,
  "i<F2>",
  "/",
  function() check("skkeleton: 欄で有効になる", vim.g.fake_skk, "hira") end,
  "ねこk",
  function() check("skkeleton: 打ちかけのローマ字を除く", picker(2), " 3 件") end,
  "<BS><CR>",
  function()
    check("skkeleton: 探して入れる", line(), "🐈")
    check("skkeleton: 探した後も元のモード", vim.g.fake_skk, "kata")
  end,
  esc(),
  -- 偽物を片付け、ここから先は skkeleton のない環境に戻す。
  function()
    vim.cmd("autocmd! fake_skk")
    vim.cmd("delfunction skkeleton#mode | delfunction skkeleton#handle")
    vim.opt.rtp:remove(vim.fn.fnamemodify("tests/fake", ":p:h"))
  end,

  -- 出すのは 16 個まで。data.lua にない絵文字(🦤 は Emoji 13.0)は、回数が多くても出さない。
  -- 顔の 16 個を 17 回〜2 回、ねこを 1 回使ったことにする。
  function()
    local h = { ["🦤"] = { count = 99, last = 99 }, ["🐱"] = { count = 1, last = 1 } }
    for i, item in ipairs(require("emoji-picker.data")[1].items) do
      if i <= 16 then
        h[item[1]] = { count = 18 - i, last = 1 + i }
      end
    end
    write_history(vim.json.encode(h))
  end,
  ":EmojiPick<CR>",
  function()
    local rows = picker(3) .. picker(4)
    check("16 個まで(2 行)", picker(5), "")
    check("data.lua にない絵文字は出さない", rows:find("🦤", 1, true), nil)
    check("17 番目は出ない", rows:find("🐱", 1, true), nil)
    check("いちばん多いものが先頭", picker(6), " " .. item(1, 1)[2])
  end,
  "q",

  -- 形の違う JSON は空とみなす。
  function() write_history('{"🐱":1}') end,
  ":EmojiPick<CR>",
  function() check("形の違う履歴は空とみなす", vim.startswith(picker(1), "[顔]"), true) end,
  "q",

  -- ファイルが壊れていても開け、使えば正しい形で書き直す。
  function()
    write_history("{こわれた")
    vim.api.nvim_buf_set_lines(0, 0, -1, false, { "" })
  end,
  ":EmojiPick<CR>",
  function() check("壊れた履歴は空とみなす", vim.startswith(picker(1), "[顔]"), true) end,
  "<CR>",
  function() check("壊れた履歴を書き直す", (history_file()["😀"] or {}).count, 1) end,

  -- 保存できない場所(親がファイル)でも、絵文字は入り、警告だけ出る。
  function()
    vim.g.emoji_picker_history_path = vim.fn.fnamemodify("tests/smoke.lua/history.json", ":p")
    vim.api.nvim_buf_set_lines(0, 0, -1, false, { "" })
    vim.notify = function(msg) warned = msg end
  end,
  ":EmojiPick<CR>",
  "<CR>",
  function()
    check("保存できなくても入る", line(), "😀")
    check("保存できないと警告", vim.startswith(warned or "", "emoji-picker: 履歴を保存できません"), true)
    vim.notify = notify
    vim.g.emoji_picker_history_path = history_path
    vim.fn.delete(vim.fn.fnamemodify(history_path, ":h"), "rf")
  end,

  -- 既定の Alt+e を止める: plugin を読む前に変数を false にすると、挿入モードにもノーマルモードにも割り当てない。
  -- 自分で Alt+e に割り当てていれば、そのモードだけ上書きしない。
  function()
    -- 全体の Alt+e を(あれば)消してから plugin を読み直す。
    local function reload()
      for _, mode in ipairs({ "i", "n" }) do
        pcall(vim.keymap.del, mode, "<M-e>")
      end
      vim.g.loaded_emoji_picker = nil
      vim.cmd("runtime plugin/emoji-picker.lua")
    end
    -- 割り当てを消さずに読み直す。自分の割り当てを残すかを確かめるときに使う。
    local function rerun()
      vim.g.loaded_emoji_picker = nil
      vim.cmd("runtime plugin/emoji-picker.lua")
    end
    local function ours(mode)
      return vim.fn.maparg("<M-e>", mode, false, true).desc == "絵文字ピッカーを開く"
    end
    check("ノーマルモードにも割り当てる", ours("n"), true)

    vim.g.emoji_picker_default_keymap = false
    reload()
    check("変数で止められる(挿入)", vim.fn.maparg("<M-e>", "i"), "")
    check("変数で止められる(ノーマル)", vim.fn.maparg("<M-e>", "n"), "")
    vim.g.emoji_picker_default_keymap = 0 -- Vim script の let g:... = 0
    reload()
    check("0 でも止められる(挿入)", vim.fn.maparg("<M-e>", "i"), "")
    check("0 でも止められる(ノーマル)", vim.fn.maparg("<M-e>", "n"), "")
    vim.g.emoji_picker_default_keymap = nil

    -- 挿入モードだけ自分で割り当てていれば、ノーマルモードには既定を割り当てる。
    vim.keymap.set("i", "<M-e>", "mine")
    rerun()
    check("自分の割り当てを残す", vim.fn.maparg("<M-e>", "i"), "mine")
    check("挿入モードの割り当てはノーマルモードと別", ours("n"), true)
    vim.keymap.del("i", "<M-e>")
    vim.keymap.set("i", "<M-e>", function() end)
    rerun()
    check("自分の割り当て(関数)を残す", ours("i"), false)

    -- ノーマルモードだけ自分で割り当てていれば、挿入モードには既定を割り当てる。
    reload()
    vim.keymap.del("n", "<M-e>")
    vim.keymap.set("n", "<M-e>", "mine")
    vim.keymap.del("i", "<M-e>")
    rerun()
    check("ノーマルモードの自分の割り当てを残す", vim.fn.maparg("<M-e>", "n"), "mine")
    check("ノーマルモードの割り当ては挿入モードと別", ours("i"), true)

    -- :map(ノーマル・ビジュアル・オペレータ待ち)で割り当てていても、ノーマルモードは上書きしない。
    reload()
    vim.keymap.del("n", "<M-e>")
    vim.cmd("map <M-e> mine")
    rerun()
    check(":map の割り当てを残す", vim.fn.maparg("<M-e>", "n"), "mine")
    vim.cmd("unmap <M-e>")

    -- :map!(挿入・コマンドライン)で割り当てていれば、挿入モードは上書きしない。
    reload()
    vim.keymap.del("i", "<M-e>")
    vim.cmd("map! <M-e> mine")
    rerun()
    check(":map! の割り当てを残す", vim.fn.maparg("<M-e>", "i"), "mine")
    vim.cmd("unmap! <M-e>")

    -- <A-e> と書いて割り当てても、同じ Alt+e とみなす。
    reload()
    vim.keymap.del("n", "<M-e>")
    vim.cmd("nnoremap <A-e> mine")
    rerun()
    check("<A-e> の割り当てを残す", vim.fn.maparg("<M-e>", "n"), "mine")
    vim.cmd("nunmap <A-e>")

    -- 今のバッファだけの割り当てがあっても、全体には割り当てる。
    for _, mode in ipairs({ "i", "n" }) do
      reload()
      vim.keymap.del(mode, "<M-e>")
      vim.keymap.set(mode, "<M-e>", "buf", { buffer = 0 })
      rerun()
      vim.keymap.del(mode, "<M-e>", { buffer = 0 })
      check("バッファだけの割り当てでは止まらない(" .. mode .. ")", ours(mode), true)
    end
  end,
}

local function run(i)
  local step = steps[i]
  if not step then
    out(failed == 0 and "ALL OK" or (failed .. " 件失敗"))
    vim.cmd(failed == 0 and "qa!" or "cq!")
    return
  end
  if type(step) == "string" then
    vim.api.nvim_feedkeys(vim.keycode(step), "t", false)
  else
    -- 確かめる手順でエラーが出ても、止まらずに失敗として数える。
    local ok, err = pcall(step)
    if not ok then
      failed = failed + 1
      out("FAIL " .. tostring(err))
    end
  end
  vim.defer_fn(function() run(i + 1) end, 80)
end

run(1)
