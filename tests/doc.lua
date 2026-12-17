-- :help の説明書(doc/emoji-picker.jax)のテスト。
-- 実行: nvim --headless -u NONE -i NONE --cmd "set rtp^=." -c "luafile tests/doc.lua"
-- いつもの設定(vimdoc-ja などが入っている)でも動く: nvim --headless -i NONE -c "luafile tests/doc.lua"
--
-- doc/tags-ja を作り直し、主なタグで :help が開くことを確かめる。
local root = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h:h")
local doc = root .. "/doc"
local file = doc .. "/emoji-picker.jax"

-- いつもの設定では、rtp に足した場所が lazy.nvim に消されていることがある。
if not vim.tbl_contains(vim.api.nvim_list_runtime_paths(), root) then
  vim.opt.rtp:prepend(root)
end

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

-- 置いてある tags-ja を消してから作る。でないと :helptags が何も書かなくても通ってしまう。
vim.fn.delete(doc .. "/tags-ja")
local ok, err = pcall(vim.cmd.helptags, doc)
check(":helptags が通る", ok or err, true)
check("tags-ja ができる", vim.fn.filereadable(doc .. "/tags-ja"), 1)
out("     helplang=" .. vim.o.helplang)

-- :help で開き、その行にタグがあるか。開いたら閉じる。
local function opens(tag)
  local ok2, err2 = pcall(vim.cmd.help, tag)
  if not ok2 then
    return err2
  end
  local name = vim.fs.normalize(vim.api.nvim_buf_get_name(0))
  local here = vim.api.nvim_get_current_line():find("*" .. tag .. "*", 1, true) ~= nil
  vim.cmd("helpclose")
  if name ~= vim.fs.normalize(file) then
    return "別のファイル: " .. name
  end
  return here
end

for _, tag in ipairs({
  "emoji-picker",
  "emoji-picker-keymap",
  "emoji-picker-<M-e>",
  "emoji-picker-keys",
  "emoji-picker-search",
  "emoji-picker-skkeleton",
  "emoji-picker-insert",
  "emoji-picker-categories",
  "emoji-picker-frequent",
  "emoji-picker-context",
  "emoji-picker-config",
  "emoji-picker-commands",
  "g:emoji_picker_default_keymap",
  "g:emoji_picker_history_path",
  ":EmojiPick",
  "emoji-picker.open()",
  "emoji-picker-lazy",
  "emoji-picker-helptags",
}) do
  check(":help " .. tag, opens(tag), true)
end

local lines = vim.fn.readfile(file)

-- |...| の飛び先が、どれもタグとしてある(この説明書か、Neovim 本体の :help)。
-- :help は打ち間違いでも近いタグを開いてしまうので、タグの一覧から同じ名前を探す。
local tags = {}
for _, f in ipairs(vim.api.nvim_get_runtime_file("doc/tags*", true)) do
  for _, l in ipairs(vim.fn.readfile(f)) do
    local name = l:match("^[^\t]+") -- 空の行もある
    if name then
      tags[name] = true
    end
  end
end
local missing = {}
for _, l in ipairs(lines) do
  for link in l:gmatch("|([^|%s]+)|") do
    if not tags[link] then
      missing[#missing + 1] = link
    end
  end
end
check("リンクの飛び先がある", table.concat(missing, " "), "")

-- 'textwidth' の 78 列に収まる(日本語は 1 文字 2 列)。タブは説明書の modeline と同じ 8 列で数える。
vim.bo.tabstop = 8
vim.o.ambiwidth = "single"
local wide = {}
for i, l in ipairs(lines) do
  if vim.fn.strdisplaywidth(l) > 78 then
    wide[#wide + 1] = tostring(i)
  end
end
check("78 列に収まる", table.concat(wide, " "), "")

-- README と同じ数・変数を書いている(片方だけ直して食い違うのを防ぐ)。絵文字の数は data.lua で数える。
local readme = table.concat(vim.fn.readfile(root .. "/README.md"), "\n")
local text = table.concat(lines, "\n")
local count = 0
for _, c in ipairs(dofile(root .. "/lua/emoji-picker/data.lua")) do
  count = count + #c.items
end
for _, word in ipairs({
  ("絵文字は %d 個"):format(count),
  "CLDR",
  "Unicode License v3",
  "6 行(48 個)",
  "16 個まで",
  "g:emoji_picker_default_keymap",
  "emoji_picker_history_path",
  "EmojiPick",
  "<M-e>",
}) do
  check("README と説明書の両方に: " .. word, readme:find(word, 1, true) ~= nil and text:find(word, 1, true) ~= nil, true)
end

out(failed == 0 and "ALL OK" or (failed .. " 件失敗"))
vim.cmd(failed == 0 and "qa!" or "cq!")
