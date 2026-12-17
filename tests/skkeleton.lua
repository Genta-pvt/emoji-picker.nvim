-- いつもの設定(lazy.nvim、本物の skkeleton)で、ピッカーの後も入力モードが続くかを確かめる。
-- 実行(リポジトリの一番上で): nvim --headless -i NONE -c "set rtp^=. | runtime plugin/emoji-picker.lua" -c "luafile tests/skkeleton.lua"
-- smoke.lua と違い、-u NONE では動かない。denops の起動を待つので数秒かかる。
--
-- 履歴は tests/tmp に保存し、いつもの stdpath('data') には書かない。
local root = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h:h")
local history_path = root .. "/tests/tmp/history.json"
vim.g.emoji_picker_history_path = history_path

local function out(s)
  io.stdout:write(s .. "\n")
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

local function line()
  return vim.api.nvim_get_current_line()
end
local function skk()
  return vim.fn["skkeleton#mode"]()
end
-- ピッカーの窓の n 行目。2 行以上ある浮いた窓を探す(1 行のものは検索の欄や skkeleton のモード表示)。
local function picker(n)
  for _, win in ipairs(vim.api.nvim_list_wins()) do
    if vim.api.nvim_win_get_config(win).relative ~= "" and vim.api.nvim_win_get_height(win) > 1 then
      return vim.api.nvim_buf_get_lines(vim.api.nvim_win_get_buf(win), n - 1, n, false)[1]
    end
  end
end

-- ピッカーが足した、モードを戻す InsertEnter の数。skkeleton 自身のもの(グループ skkeleton)は数えない。
local function ours()
  local n = 0
  for _, a in ipairs(vim.api.nvim_get_autocmds({ event = "InsertEnter", buffer = 0 })) do
    if not a.group then
      n = n + 1
    end
  end
  return n
end

-- 1 手 = 文字列ならキー入力、関数なら確認や準備。
local function clear()
  return function() vim.api.nvim_buf_set_lines(0, 0, -1, false, { "" }) end
end
-- 有効にして、mode が hira 以外ならそのモードに切り替える。
local function enable(mode)
  local funcs = { kata = "katakana", hankata = "hankatakana", zenkaku = "zenkaku", abbrev = "abbrev" }
  return function()
    vim.fn["skkeleton#handle"]("enable", vim.empty_dict())
    if funcs[mode] then
      vim.fn["skkeleton#handle"]("handleKey", { ["function"] = funcs[mode] })
    end
  end
end

local steps = {
  -- 前の回が途中で止まって履歴が残っていても、顔から始まるようにする。
  function() vim.fn.delete(history_path) end,
  -- ピッカーは既定の Alt+e で開く。いつもの設定のほかの割り当てに取られていないか、先に確かめる。
  function()
    check("Alt+e がピッカー", vim.fn.maparg("<M-e>", "i", false, true).desc, "絵文字ピッカーを開く")
    check("ノーマルモードの Alt+e もピッカー", vim.fn.maparg("<M-e>", "n", false, true).desc, "絵文字ピッカーを開く")
  end,
  -- いつも使っている履歴(stdpath('data') の history.json)の絵文字が、data.lua にすべてある。
  -- 読むだけで、書き込まない。
  function()
    local f = io.open(vim.fn.stdpath("data") .. "/emoji-picker/history.json", "r")
    check("いつもの history.json がある", f ~= nil, true)
    if not f then
      return
    end
    local h = vim.json.decode(f:read("*a"))
    f:close()
    local have, lost = {}, {}
    for _, c in ipairs(require("emoji-picker.data")) do
      for _, item in ipairs(c.items) do
        have[item[1]] = true
      end
    end
    for emoji in pairs(h) do
      if not have[emoji] then
        lost[#lost + 1] = emoji
      end
    end
    out(("     いつもの history.json は %d 個"):format(vim.tbl_count(h)))
    check("いつもの履歴の絵文字が残る", table.concat(lost, " "), "")
  end,
}
-- どのモードでも、絵文字を入れた後とキャンセルした後に同じモードで打てる。
-- abbrev(▽ の変換の途中)だけは、ひらがなに戻る。
-- 先頭の 😀 は顔の 1 つ目(履歴がないので顔から始まる)。
local cases = {
  { "hira", "hira", "あ" },
  { "kata", "kata", "ア" },
  { "hankata", "hankata", "ｱ" },
  { "zenkaku", "zenkaku", "ａ" },
  { "abbrev", "hira", "あ" },
}
for _, c in ipairs(cases) do
  local mode, after, a = c[1], c[2], c[3]
  vim.list_extend(steps, {
    clear(),
    "i",
    enable(mode),
    function() check(mode .. ": 開く前", skk(), mode) end,
    "<M-e>",
    "<CR>",
    function()
      check(mode .. ": 入れた後のモード", skk(), after)
      check(mode .. ": 戻す autocmd が残らない", ours(), 0)
    end,
    "a",
    function() check(mode .. ": 続きが打てる", line(), "😀" .. a) end,
    "<M-e>",
    "<Esc>",
    function() check(mode .. ": キャンセルした後のモード", skk(), after) end,
    "a",
    function() check(mode .. ": キャンセル後も打てる", line(), "😀" .. a .. a) end,
    "<Esc>",
  })
end

-- 無効のまま開いたら、無効のまま。前の Esc で keepState が i で有効に戻すので、先に無効にする。
vim.list_extend(steps, {
  clear(),
  function() vim.fn.delete(history_path) end,
  "i",
  function() vim.fn["skkeleton#handle"]("disable", vim.empty_dict()) end,
  function() check("無効: 開く前", skk(), "") end,
  "<M-e>",
  "<CR>",
  "a",
  function()
    check("無効: 無効のまま", skk(), "")
    check("無効: そのまま打てる", line(), "😀a")
  end,
  "<Esc>",

  -- ピッカーの後に Esc で抜けても、skkeleton 自身の keepState はいつもどおり働く(次の i でひらがな)。
  clear(),
  "i",
  enable("hira"),
  "<M-e>",
  "<CR>",
  "<Esc>",
  "i",
  function() check("ピッカーの後も keepState が働く", skk(), "hira") end,
  "<Esc>",

  -- 検索: / で欄に移ると skkeleton が有効になり、ローマ字で打った「ねこ」で絞り込める。
  -- 入れた後は、開く前のモード(カタカナ)に戻る。
  clear(),
  function() vim.fn.delete(history_path) end,
  "i",
  enable("kata"),
  "<M-e>",
  "/",
  function() check("検索: 欄で有効になる", skk(), "hira") end,
  "neko",
  function()
    check("検索: ひらがなで打てる", line(), "ねこ")
    check("検索: 絞り込める", vim.startswith(picker(3), " 🐈 "), true)
    check("検索: 補完の窓が出ない", vim.fn.pumvisible(), 0)
  end,
  "<BS><BS>",
  function() check("検索: 消すと元に戻る", picker(1), "[顔] 人  動物  自然  食べ物  旅行  活動  物  記号 ") end,
  "neko",
  "<CR>",
  function()
    check("検索: 入れた後のモード", skk(), "kata")
    check("検索: 戻す autocmd が残らない", ours(), 0)
  end,
  "a",
  function() check("検索: 続きが打てる", line(), "🐈ア") end,
  "<Esc>",

  -- 無効のまま開いたら、欄で有効にしても、戻った後は無効のまま。
  clear(),
  "i",
  function() vim.fn["skkeleton#handle"]("disable", vim.empty_dict()) end,
  "<M-e>",
  "/",
  "neko",
  "<CR>",
  "a",
  function()
    check("検索: 無効なら無効のまま", skk(), "")
    check("検索: 無効でも打てる", line(), "🐈a")
  end,
  "<Esc>",

  -- 漢字に変換しても探せる(キーワードの「猫」)。猫がキーワードにある絵文字の先頭は、顔の 😺。
  clear(),
  "i",
  enable("hira"),
  "<M-e>",
  "/",
  "Neko<Space>",
  function() check("検索: 変換中も探せる", (picker(3) .. picker(4)):find("🐱", 1, true) ~= nil, true) end,
  -- 1 回目の <CR> は skkeleton が確定に使う。2 回目で入る。
  "<CR>",
  function() check("検索: 1 回目の <CR> は確定", line(), "猫") end,
  "<CR>",
  function() check("検索: 2 回目の <CR> で入る", line(), "😺") end,
  "<Esc>",

  -- 例: ローマ字の ame(あめ)でも、変換した「雨」でも 🌧 が先頭に出る。
  clear(),
  "i",
  enable("hira"),
  "<M-e>",
  "/",
  "ame",
  function()
    check("検索: あめ", line(), "あめ")
    check("検索: あめで 🌧 が先頭", vim.startswith(picker(3), " 🌧 "), true)
  end,
  "<BS><BS>",
  "Ame<Space>",
  function() out("     変換の 1 つ目: " .. line()) end,
  -- 辞書の 1 つ目が「雨」でなければ、次の候補へ送る(「飴」「雨」など、辞書の並びは環境しだい)。
  function()
    if not line():find("雨", 1, true) then
      vim.api.nvim_feedkeys(" ", "t", false)
    end
  end,
  function()
    check("検索: 雨に変換", line():find("雨", 1, true) ~= nil, true)
    check("検索: 雨で 🌧 が先頭", vim.startswith(picker(3), " 🌧 "), true)
  end,
  "<CR>",
  "<CR>",
  function() check("検索: 🌧 が入る", line(), "🌧") end,
  "<Esc>",

  -- 例: 「ぱん」で 🍞 が先頭(👊 パンチや 🐼 パンダより先)。
  clear(),
  "i",
  enable("hira"),
  "<M-e>",
  "/",
  "pann",
  function()
    out("     pann: " .. line())
    check("検索: ぱんで 🍞 が先頭", vim.startswith(picker(3), " 🍞 "), true)
  end,
  "<Esc>", -- 欄からピッカーへ
  "<Esc>", -- 絞り込みをやめる
  "q",
  "<Esc>",

  -- ノーマルモードから探した後、次の i で skkeleton が勝手に有効にならない。
  clear(),
  "i",
  function() vim.fn["skkeleton#handle"]("disable", vim.empty_dict()) end,
  "<Esc>",
  ":EmojiPick<CR>",
  "/",
  "neko",
  "<CR>",
  function()
    check("検索: ノーマルモードから入れる", line(), "🐈")
    check("検索: ノーマルモードに戻る", vim.api.nvim_get_mode().mode, "n")
  end,
  "i",
  function() check("検索: 次の i で有効にならない", skk(), "") end,
  "<Esc>",
  function() vim.fn.delete(root .. "/tests/tmp", "rf") end,
})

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
    local ok, err = pcall(step)
    if not ok then
      failed = failed + 1
      out("FAIL " .. tostring(err))
    end
  end
  -- skkeleton は denops(別のプロセス)と行き来するので、smoke.lua より長めに待つ。
  vim.defer_fn(function() run(i + 1) end, 300)
end

-- denops が skkeleton を読み込むまで待つ。来なければ失敗で終わる。
local tries = 0
local function wait()
  tries = tries + 1
  local ok, loaded = pcall(vim.fn["denops#plugin#is_loaded"], "skkeleton")
  if ok and loaded == 1 then
    run(1)
  elseif tries > 60 then
    out("FAIL skkeleton が読み込まれない")
    vim.cmd("cq!")
  else
    vim.defer_fn(wait, 500)
  end
end
wait()
