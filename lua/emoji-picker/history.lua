-- 使った絵文字の記録。回数と最後に使った順番を JSON ファイルに残し、再起動しても覚えておく。
-- 読み書きのたびにファイルを読み直すので、Neovim を 2 つ開いていても、ほぼ食い違わない
-- (ちょうど同時に使うと、片方の 1 回分が消えることはある)。
local M = {}

-- 保存先。vim.g.emoji_picker_history_path で変えられる(テストでは work の中に向ける)。
function M.path()
  return vim.g.emoji_picker_history_path or (vim.fn.stdpath("data") .. "/emoji-picker/history.json")
end

-- { [絵文字] = { count = 使った回数, last = 最後に使った順番 } } を返す。
-- ファイルがない・壊れているときは空として扱う。
function M.load()
  local ok, lines = pcall(vim.fn.readfile, M.path())
  if not ok then
    return {}
  end
  local ok2, t = pcall(vim.json.decode, table.concat(lines, "\n"))
  local h = {}
  if ok2 and type(t) == "table" then
    for emoji, v in pairs(t) do
      if type(emoji) == "string" and type(v) == "table" and type(v.count) == "number" and type(v.last) == "number" then
        h[emoji] = v
      end
    end
  end
  return h
end

-- 絵文字を 1 回使ったと記録する。保存に失敗しても、絵文字の挿入は止めない。
function M.record(emoji)
  local h = M.load()
  local last = 0
  for _, v in pairs(h) do
    last = math.max(last, v.last)
  end
  local e = h[emoji] or { count = 0 }
  e.count = e.count + 1
  e.last = last + 1
  h[emoji] = e

  -- 一時ファイルに書いてから名前を変える。途中で失敗しても、今までの履歴は壊れない。
  local path = M.path()
  local tmp = path .. ".tmp"
  pcall(vim.fn.mkdir, vim.fn.fnamemodify(path, ":h"), "p")
  local ok, res = pcall(vim.fn.writefile, { vim.json.encode(h) }, tmp)
  if not (ok and res == 0 and vim.uv.fs_rename(tmp, path)) then
    vim.notify("emoji-picker: 履歴を保存できません: " .. path, vim.log.levels.WARN)
  end
end

-- 使った絵文字を、回数の多い順に返す。同じ回数なら最近使ったほうを先にする。
function M.sorted()
  local list = {}
  for emoji, v in pairs(M.load()) do
    list[#list + 1] = { emoji = emoji, count = v.count, last = v.last }
  end
  table.sort(list, function(a, b)
    if a.count ~= b.count then
      return a.count > b.count
    end
    return a.last > b.last
  end)
  local emojis = {}
  for i, x in ipairs(list) do
    emojis[i] = x.emoji
  end
  return emojis
end

return M
