if vim.g.loaded_emoji_picker then
  return
end
vim.g.loaded_emoji_picker = true

-- vim.uv や vim.keycode を使うので 0.10 から。古い版では、開いたときに分かりにくいエラーになる前に止める。
if vim.fn.has("nvim-0.10") == 0 then
  vim.notify("emoji-picker: Neovim 0.10 以上が要ります。読み込みをやめました", vim.log.levels.WARN)
  return
end

vim.api.nvim_create_user_command("EmojiPick", function()
  require("emoji-picker").open()
end, { desc = "絵文字ピッカーを開く" })

-- 挿入モードとノーマルモードの Alt+e で開く。vim.g.emoji_picker_default_keymap = false(Vim script なら 0)で両方止める。
-- 自分で Alt+e に何か割り当てていれば、そのモードではそちらを残す。見るのは全体の割り当てだけ。
-- maparg() は今のバッファだけの割り当ても拾うので使わない(拾うとほかのバッファでも開けなくなる)。
local function mapped(mode, lhs)
  for _, m in ipairs(vim.api.nvim_get_keymap(mode)) do
    if m.lhs == lhs then
      return true
    end
  end
  return false
end

local default = vim.g.emoji_picker_default_keymap
if default ~= false and default ~= 0 then
  -- ビジュアルモードには割り当てない。選んだ範囲をどうするか(置き換えるか、後ろに足すか)が決まっていないため。
  for _, mode in ipairs({ "i", "n" }) do
    if not mapped(mode, "<M-e>") then
      vim.keymap.set(mode, "<M-e>", function()
        require("emoji-picker").open()
      end, { desc = "絵文字ピッカーを開く" })
    end
  end
end
