-- 絵文字ピッカー本体。浮いた窓に絵文字を格子状に並べ、選んだものを元の場所に入れる。
local data = require("emoji-picker.data")
local history = require("emoji-picker.history")

local M = {}

local COLS = 8 -- 1 行に並べる絵文字の数
local MAX_ROWS = 6 -- 窓に出す絵文字の行数の上限。これより多いカテゴリは、窓の中で上下に送る
local MAX_WIDTH = 50 -- 窓の幅の上限。data.lua の 9 カテゴリの見出しがちょうど入る
local MAX_EXTRA = 16 -- 「前の言葉」「よく使う」に出す数。2 行分
local ns = vim.api.nvim_create_namespace("emoji-picker")

-- 窓を開いている間だけ使う状態。閉じたら nil に戻す。
-- top は窓のいちばん上に見せている絵文字の行(1 始まり)。MAX_ROWS 行より多いときだけ 1 以外になる。
-- width は窓の幅(見出しを詰めるときに使う)。
-- 探している間は、swin(検索の欄の窓)、query(探している言葉)、found(見つかった絵文字)、
-- total(見つかった数。found は MAX_EXTRA 個まで)が加わる。
local state

-- 名前を含むが、別の意味でよく打つ言葉。一致を探す前に消す(「食べたこと」で 🐙 を出さない)。
local NOT_NAMES = {
  "たこと", "たころ", "ほしい", "ほしか", "ほしく", "ですし", "ますし", "たしかめ", "確かめ", "あくま",
  "日本", "本当", "基本", "本日", "本人",
  -- CLDR のカタカナの名前(ベル、サイ、クリ、プリン)が入っている外来語。
  "レベル", "サイト", "クリック", "プリント",
}

-- 検索で同じに扱うため、カタカナをひらがなに、全角英数を半角にし、英字を小文字にする。
local function fold(s)
  local cps = vim.fn.str2list(s)
  for i, c in ipairs(cps) do
    if c >= 0x30A1 and c <= 0x30F6 then
      cps[i] = c - 0x60
    elseif c >= 0xFF01 and c <= 0xFF5E then
      cps[i] = c - 0xFEE0
    end
  end
  return vim.fn.list2str(cps):lower()
end

-- 絵文字ごとの、そろえた(fold した)名前と、ほかの言葉(キーワードと読み)。1000 個を超えるので、一度だけ作って覚えておく。
-- 鍵は data.lua の行そのもの(テストが一時的に足した行も、初めて見たときに作る)。
local folded = setmetatable({}, { __mode = "k" })
local function words_of(item)
  local w = folded[item]
  if not w then
    -- long: 2 文字以上の名前か(「前の言葉」で見るか)。
    w = { name = fold(item[2]), long = vim.fn.strchars(item[2]) > 1, others = {} }
    for _, word in ipairs(vim.list_extend(vim.list_extend({}, item[3] or {}), item[4] or {})) do
      w.others[#w.others + 1] = fold(word)
    end
    folded[item] = w
  end
  return w
end

-- text の中に名前が出てくる絵文字を返す。カーソルに近い(後ろで一致した)ものほど先にする。
-- 見るのは 2 文字以上の名前だけ。CLDR のキーワードは「顔」「手」のように広く、1 文字の名前(目、家、城 など)は
-- 熟語の一部によく出て、どちらもふだんの文に当たりすぎるため。
-- 探す(/)ときと違い、カタカナとひらがなをそろえない。そろえると「しかし」で 🦌 シカ、「確かに」で 🦀 カニが出る。
local function context_items(text)
  for _, w in ipairs(NOT_NAMES) do
    -- 同じ長さの空白に置き換え、ほかの一致の位置をずらさない。
    text = text:gsub(vim.pesc(w), (" "):rep(#w))
  end
  local found = {}
  for _, c in ipairs(data) do
    for _, item in ipairs(c.items) do
      local word = item[2]
      local last = 0 -- いちばん後ろで一致した位置(終わりのバイト)
      local s, e
      if words_of(item).long then
        s, e = text:find(word, 1, true)
      end
      while s do
        last = math.max(last, e)
        s, e = text:find(word, s + 1, true)
      end
      if last > 0 then
        found[#found + 1] = { item = item, last = last, order = #found }
      end
    end
  end

  -- 同じ位置で終わるものは data.lua の順にする。
  table.sort(found, function(a, b)
    if a.last ~= b.last then
      return a.last > b.last
    end
    return a.order < b.order
  end)
  local list = {}
  for i = 1, math.min(#found, MAX_EXTRA) do
    list[i] = found[i].item
  end
  return list
end

-- 開くときのカテゴリ一覧。before(カーソルより前の文字)に合う絵文字があれば先頭に「前の言葉」を、
-- 使った絵文字があればその次に「よく使う」を足す。開いたときは先頭のカテゴリから始まる。
local function categories(before)
  local names = {}
  for _, c in ipairs(data) do
    for _, item in ipairs(c.items) do
      names[item[1]] = item[2]
    end
  end

  local frequent = {}
  for _, emoji in ipairs(history.sorted()) do
    -- data.lua から消えた絵文字は名前が分からないので出さない。
    if names[emoji] and #frequent < MAX_EXTRA then
      frequent[#frequent + 1] = { emoji, names[emoji] }
    end
  end

  local cats = {}
  local context = context_items(before)
  if #context > 0 then
    cats[#cats + 1] = { name = "前の言葉", items = context }
  end
  if #frequent > 0 then
    cats[#cats + 1] = { name = "よく使う", items = frequent }
  end
  vim.list_extend(cats, data)
  return cats
end

-- カーソルより前の文字。ノーマルモードではカーソルの文字の後ろに入れるので、その文字まで含める。
local function text_before(col, insert)
  local line = vim.api.nvim_get_current_line()
  if not insert then
    col = col + #vim.fn.strcharpart(line:sub(col + 1), 0, 1)
  end
  return line:sub(1, col)
end

-- 名前、キーワード、読みのどれかに query を含む絵文字を、全カテゴリから探す。並びは、
-- 名前が query そのもの(「ねこ」で 🐈 ネコ)、キーワードか読みがそのもの(🐱 ネコの顔)、
-- 一部に含むもの、の順。それぞれの中は data.lua の順(「パン」で 👊 パンチより 🍞 食パンを先に)。
-- 窓の大きさを変えないよう MAX_EXTRA 個までにし、見つかった数も返す。
local function search_items(query)
  local q = fold(query)
  local name, exact, partial = {}, {}, {}
  for _, c in ipairs(data) do
    for _, item in ipairs(c.items) do
      local w = words_of(item)
      local hit
      if w.name == q then
        hit = name
      else
        hit = w.name:find(q, 1, true) and partial
        for _, word in ipairs(w.others) do
          if word == q then
            hit = exact
            break
          elseif word:find(q, 1, true) then
            hit = partial
          end
        end
      end
      if hit then
        hit[#hit + 1] = item
      end
    end
  end
  local all = vim.list_extend(vim.list_extend(name, exact), partial)
  local found = {}
  for i = 1, math.min(#all, MAX_EXTRA) do
    found[i] = all[i]
  end
  return found, #all
end

-- 絞り込んでいれば、見つかった絵文字。いなければ今のカテゴリの絵文字。
local function items()
  return state.found or state.cats[state.cat].items
end

-- カテゴリの見出し。窓の幅に収まらないときは、今のカテゴリの前後だけを出し、隠れた側に < > を付ける。
local function header()
  local tabs, widths, total = {}, {}, 0
  for i, c in ipairs(state.cats) do
    tabs[i] = i == state.cat and ("[" .. c.name .. "]") or (" " .. c.name .. " ")
    widths[i] = vim.fn.strdisplaywidth(tabs[i])
    total = total + widths[i]
  end
  if total <= state.width then
    return table.concat(tabs)
  end
  -- 印の 2 列を残した幅に入るあいだ、今のカテゴリから右と左に 1 つずつ広げる。
  local first, last, used = state.cat, state.cat, widths[state.cat]
  local grown = true
  while grown do
    grown = false
    if last < #tabs and used + widths[last + 1] <= state.width - 2 then
      last = last + 1
      used = used + widths[last]
      grown = true
    end
    if first > 1 and used + widths[first - 1] <= state.width - 2 then
      first = first - 1
      used = used + widths[first]
      grown = true
    end
  end
  return (first > 1 and "<" or "") .. table.concat(tabs, "", first, last) .. (last < #tabs and ">" or "")
end

-- 窓の中身を描き直し、選択中の絵文字に色を付ける。
local function render()
  local list = items()
  local rows = math.ceil(#list / COLS)
  -- 選んでいる絵文字の行が窓に入るよう、見せ始める行(state.top)をずらす。
  local cur = math.ceil(state.idx / COLS)
  if cur < state.top then
    state.top = cur
  elseif cur > state.top + MAX_ROWS - 1 then
    state.top = cur - MAX_ROWS + 1
  end
  local bottom = math.min(rows, state.top + MAX_ROWS - 1) -- 見せる最後の行

  local lines = {}
  if state.found then
    -- 1 行目には検索の欄が重なるので、見つかった数は 2 行目に出す。
    local n = #state.found
    lines[1] = ""
    if n == 0 then
      lines[2] = " 見つかりません"
    elseif state.total > n then
      lines[2] = (" %d 件中 %d 件"):format(state.total, n)
    else
      lines[2] = (" %d 件"):format(n)
    end
  else
    lines[1] = header()
    -- 上に隠れた行があれば ▲ を出す。
    lines[2] = state.top > 1 and " ▲" or ""
  end

  -- spans[i] = { 行(0 始まり), 開始バイト, 終了バイト }。色付けとカーソル移動に使う。
  local spans = {}
  for r = state.top, bottom do
    local row, parts, col = #lines, {}, 0
    for j = (r - 1) * COLS + 1, math.min(r * COLS, #list) do
      local cell = " " .. list[j][1] .. " "
      spans[j] = { row, col, col + #cell }
      parts[#parts + 1] = cell
      col = col + #cell
    end
    lines[#lines + 1] = table.concat(parts)
  end
  -- 下に隠れた行があれば ▼ を出す。
  lines[#lines + 1] = bottom < rows and " ▼" or ""
  lines[#lines + 1] = list[state.idx] and (" " .. list[state.idx][2]) or ""

  vim.bo[state.buf].modifiable = true
  vim.api.nvim_buf_set_lines(state.buf, 0, -1, false, lines)
  vim.bo[state.buf].modifiable = false

  vim.api.nvim_buf_clear_namespace(state.buf, ns, 0, -1)
  local sp = spans[state.idx]
  if sp then
    vim.api.nvim_buf_set_extmark(state.buf, ns, sp[1], sp[2], { end_col = sp[3], hl_group = "PmenuSel" })
    vim.api.nvim_win_set_cursor(state.win, { sp[1] + 1, sp[2] })
  end
end

local function move(dx, dy)
  local n = #items()
  state.idx = math.max(1, math.min(n, state.idx + dx + dy * COLS))
  render()
end

-- 検索の欄を開いている間は、カテゴリを切り替えない(見出しが欄の下に隠れるため。戻るのは <Esc>)。
local function switch(d)
  if state.swin then
    return
  end
  state.cat = (state.cat - 1 + d) % #state.cats + 1
  state.idx = 1
  render()
end

-- skkeleton のモード(hira、kata など)。入っていないか無効なら ""。
local function skk_mode()
  local ok, mode = pcall(vim.fn["skkeleton#mode"])
  return ok and mode or ""
end

-- skkeleton のモードと、そこへ切り替える関数。ひらがなは有効にするだけでなる(keepMode が false のとき)。
-- abbrev(▽ の変換の途中)は、読みが窓を開いたときに消えているので戻さず、ひらがなにする。
local SKK_FUNCS = { kata = "katakana", hankata = "hankatakana", zenkaku = "zenkaku" }

-- skkeleton は窓を離れると無効になり、keepState でも戻らない。開く前のモードで有効にし直す。
local function skk_restore(mode)
  vim.fn["skkeleton#handle"]("enable", vim.empty_dict())
  if SKK_FUNCS[mode] and skk_mode() ~= mode then
    vim.fn["skkeleton#handle"]("handleKey", { ["function"] = SKK_FUNCS[mode] })
  end
end

-- 挿入モードを (row, col) から再開する。行末なら startinsert! で末尾に付ける。
-- skk が "" でなければ、挿入モードに入ったところで skkeleton をそのモードに戻す。
local function resume_insert(row, col, skk)
  local line = vim.api.nvim_buf_get_lines(0, row - 1, row, false)[1]
  vim.api.nvim_win_set_cursor(0, { row, col })
  if skk ~= "" then
    vim.api.nvim_create_autocmd("InsertEnter", {
      buffer = 0,
      once = true,
      -- denops が止まっていても、絵文字を入れたところで止めない。
      callback = function() pcall(skk_restore, skk) end,
    })
  end
  vim.cmd(col >= #line and "startinsert!" or "startinsert")
end

-- 検索の欄とピッカーの窓を閉じる。欄はピッカーの窓に重ねているので先に閉じる。
local function close(s)
  if s.swin and vim.api.nvim_win_is_valid(s.swin) then
    vim.api.nvim_win_close(s.swin, true)
  end
  if vim.api.nvim_win_is_valid(s.win) then
    vim.api.nvim_win_close(s.win, true)
  end
end

-- 窓を閉じて元の窓に戻る。emoji が nil なら何も入れない(キャンセル)。
local function finish(emoji)
  local s = state
  state = nil
  close(s)
  if not vim.api.nvim_win_is_valid(s.origin) then
    return
  end
  vim.api.nvim_set_current_win(s.origin)

  local row, col = s.pos[1], s.pos[2]
  if s.insert then
    if emoji then
      vim.api.nvim_buf_set_text(0, row - 1, col, row - 1, col, { emoji })
      col = col + #emoji
    end
    resume_insert(row, col, s.skk)
  elseif emoji then
    vim.api.nvim_put({ emoji }, "c", true, true)
  end

  if emoji then
    history.record(emoji)
  end
end

-- ピッカーの窓でも検索の欄でもない窓へ移ったら(<C-w> など)、何も入れずに閉じる。
local function close_on_leave(s, buf)
  vim.api.nvim_create_autocmd("WinLeave", {
    buffer = buf,
    callback = function()
      vim.schedule(function()
        local cur = vim.api.nvim_get_current_win()
        if state == s and cur ~= s.win and cur ~= s.swin then
          state = nil
          close(s)
          -- 検索の欄から移ったときは挿入モードのままなので、抜ける。
          vim.cmd("stopinsert")
        end
      end)
    end,
  })
end

-- 検索の欄の文字で絞り込む。空なら絞り込みをやめ、元のカテゴリに戻る。
-- 言葉が変わらなければ何もしない(<CR> の改行で、選んでいた位置を先頭に戻さない)。
local function filter(query)
  -- skkeleton が欄に出す変換の印(▽ ▼)は除く。「▼猫」なら「猫」で探す。
  query = query:gsub("▽", ""):gsub("▼", "")
  if skk_mode() ~= "" then
    -- 打ちかけのローマ字(「ねk」の k)も欄に出るので、それも除く。
    query = query:gsub("%a+$", "")
  end
  if query == state.query then
    return
  end
  state.query = query
  if query == "" then
    state.found = nil
  else
    state.found, state.total = search_items(query)
  end
  state.idx = 1
  render()
end

-- 絞り込みをやめ、検索の欄を閉じる。ピッカーの窓にいるときに呼ぶ。
local function clear_search()
  local swin = state.swin
  state.swin, state.query, state.found = nil, nil, nil
  if vim.api.nvim_win_is_valid(swin) then
    vim.api.nvim_win_close(swin, true)
  end
  vim.api.nvim_win_set_config(state.win, { title = " 絵文字 ", title_pos = "center" })
  state.idx = 1
  render()
end

-- 検索の欄を窓の 1 行目(カテゴリの見出し)に重ねて開き、挿入モードで打ち始める。開いていれば続きから打つ。
-- 欄では <CR> も <Esc> も割り当てない。skkeleton が変換の確定や取り消しに使うので、ぶつけないため。
-- 代わりに、改行が入ったら「入れる」、挿入モードを抜けたら「ピッカーに戻る」とみなす。
local function open_search()
  local s = state
  if not s.swin then
    local buf = vim.api.nvim_create_buf(false, true)
    vim.bo[buf].bufhidden = "wipe"
    s.swin = vim.api.nvim_open_win(buf, false, {
      relative = "win",
      win = s.win,
      row = 0,
      col = 0,
      width = vim.api.nvim_win_get_width(s.win),
      height = 1,
      style = "minimal",
      zindex = 60, -- ピッカーの窓(既定の 50)より上
    })
    vim.api.nvim_win_set_config(s.win, { title = " 絵文字を探す ", title_pos = "center" })
    s.query = ""

    -- 名前はひらがなが多いので、skkeleton があれば有効にして打ち始める。なければ何もしない。
    vim.api.nvim_create_autocmd("InsertEnter", {
      buffer = buf,
      callback = function() pcall(vim.fn["skkeleton#handle"], "enable", vim.empty_dict()) end,
    })
    vim.api.nvim_create_autocmd("TextChangedI", {
      buffer = buf,
      callback = function()
        local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
        filter(table.concat(lines))
        if #lines > 1 then
          -- 何も打たずに <CR> を押したときは入れず、ピッカーに戻るだけにする。
          s.enter = s.found ~= nil
          vim.api.nvim_feedkeys(vim.keycode("<Esc>"), "n", false)
        end
      end,
    })
    vim.api.nvim_create_autocmd("InsertLeave", {
      buffer = buf,
      callback = function()
        if state ~= s then
          return
        end
        local item = s.enter and items()[s.idx]
        s.enter = nil
        if item then
          -- 挿入モードを抜け切ってから入れる。でないと、元の窓で挿入モードに戻れない。
          vim.schedule(function() finish(item[1]) end)
          return
        end
        -- 入れずに <CR> で抜けたときの改行は消しておく。
        local text = table.concat(vim.api.nvim_buf_get_lines(buf, 0, -1, false))
        vim.api.nvim_buf_set_lines(buf, 0, -1, false, { text })
        vim.api.nvim_set_current_win(s.win)
      end,
    })
    close_on_leave(s, buf)
  end
  vim.api.nvim_set_current_win(s.swin)
  vim.cmd("startinsert!")
end

local function open_window(s)
  -- 窓の大きさは全カテゴリで最大のものに合わせ、切り替えても揺れないようにする。
  -- 高さは MAX_ROWS 行まで。それより多いカテゴリは、選ぶ位置に合わせて上下に送る。
  -- 幅は MAX_WIDTH まで。見出しが入りきらなければ、header() が今のカテゴリの前後だけを出す。
  local max_items, tabs = 0, 0
  for _, c in ipairs(s.cats) do
    max_items = math.max(max_items, #c.items)
    tabs = tabs + vim.fn.strdisplaywidth(c.name) + 2
  end
  s.width = math.max(COLS * 4, math.min(tabs, MAX_WIDTH))
  local height = 2 + math.min(math.ceil(max_items / COLS), MAX_ROWS) + 2

  s.buf = vim.api.nvim_create_buf(false, true)
  vim.bo[s.buf].bufhidden = "wipe"
  s.win = vim.api.nvim_open_win(s.buf, true, {
    relative = "cursor",
    row = 1,
    col = 0,
    width = s.width,
    height = height,
    style = "minimal",
    border = "rounded",
    title = " 絵文字 ",
    title_pos = "center",
  })
  state = s
  render()

  local function map(lhs, fn)
    vim.keymap.set("n", lhs, fn, { buffer = s.buf, nowait = true })
  end
  map("h", function() move(-1, 0) end)
  map("l", function() move(1, 0) end)
  map("k", function() move(0, -1) end)
  map("j", function() move(0, 1) end)
  map("<Left>", function() move(-1, 0) end)
  map("<Right>", function() move(1, 0) end)
  map("<Up>", function() move(0, -1) end)
  map("<Down>", function() move(0, 1) end)
  map("<Tab>", function() switch(1) end)
  map("<S-Tab>", function() switch(-1) end)
  map("<CR>", function()
    local item = items()[state.idx]
    if item then
      finish(item[1])
    end
  end)
  map("/", open_search)
  map("q", function() finish(nil) end)
  -- 探している間の <Esc> は、絞り込みをやめるだけ。もう一度押すと閉じる。
  map("<Esc>", function()
    if state.swin then
      clear_search()
    else
      finish(nil)
    end
  end)

  close_on_leave(s, s.buf)
end

-- 何もしない。設定は vim.g で書く。lazy.nvim で opts = {} や config = true と書くと呼ばれるので、
-- そのときにエラーにならないよう置いてある。
function M.setup(_) end

-- ピッカーを開く。ノーマルモードならカーソルの後ろに、挿入モードならカーソル位置に入れる。
-- 前の言葉に合う絵文字があれば「前の言葉」から、なければ使った絵文字の「よく使う」から始まる。
function M.open()
  if state then
    return
  end
  local pos = vim.api.nvim_win_get_cursor(0)
  local insert = vim.api.nvim_get_mode().mode:sub(1, 1) == "i"
  local s = {
    origin = vim.api.nvim_get_current_win(),
    pos = pos,
    insert = insert,
    cats = categories(text_before(pos[2], insert)),
    cat = 1,
    idx = 1,
    top = 1,
    skk = insert and skk_mode() or "", -- 閉じた後に戻す skkeleton のモード
  }
  if s.insert then
    -- stopinsert はマッピングが終わってから効くので、窓を開くのは次の機会に回す。
    vim.cmd("stopinsert")
    vim.schedule(function() open_window(s) end)
  else
    open_window(s)
  end
end

return M
