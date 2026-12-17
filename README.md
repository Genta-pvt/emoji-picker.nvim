# emoji-picker.nvim

浮いた窓から絵文字を選んで入れる Neovim プラグイン。

## 動いている様子

<!-- ここに GIF を置く。例: ![動いている様子](assets/demo.gif) -->

## 特徴

- [skkeleton](https://github.com/vim-skk/skkeleton) と一緒に使える。検索の欄でひらがなが打てて、閉じた後は skkeleton の入力モードが開く前のまま戻る
- ひらがなや漢字で探せる(「ねこ」「雨」など)
- 絵文字は 1058 個、9 カテゴリ(顔・人・動物・自然・食べ物・旅行・活動・物・記号)
- よく使う絵文字と、カーソルの前に打った言葉に合う絵文字が、先頭のカテゴリ(「よく使う」「前の言葉」)に並ぶ

## 必要なもの

- Neovim 0.10 以上
- 絵文字を表示できる端末とフォント
- skkeleton(なくても動く)

## インストール

[lazy.nvim](https://github.com/folke/lazy.nvim) の例:

```lua
{ "Genta-pvt/emoji-picker.nvim" }
```

遅延読み込みにするなら、`keys` で `<M-e>` を指定する。`cmd = "EmojiPick"` だけだと、一度 `:EmojiPick` を打つまで Alt+e が効かない。

```lua
{
  "Genta-pvt/emoji-picker.nvim",
  keys = { { "<M-e>", mode = { "n", "i" } } },
}
```

`setup()` は要らない(設定は下の「設定」の変数で書く)。`opts = {}` と書いても動く。

## 使い方

挿入モードかノーマルモードで Alt+e を押すか、`:EmojiPick` を打つと窓が開く。選んで `<CR>` を押すと絵文字が入り、開く前のモードに戻る。

- ノーマルモードから開くと、カーソルの後ろに入る
- 挿入モードから開くと、カーソル位置に入り、そのまま打ち続けられる
- ビジュアルモードでは開かないので、`<Esc>` で抜けてから押す
- Mac では、端末の設定で Option キーを Meta として送るようにしないと、Alt+e が届かないことがある

## ピッカーのキー

| キー | 動き |
|---|---|
| `h` `j` `k` `l` / 矢印 | 選ぶ |
| `<Tab>` / `<S-Tab>` | カテゴリを切り替える |
| `<CR>` | 入れる |
| `/` | 名前で探す |
| `q` / `<Esc>` | やめる |

窓には 6 行(48 個)まで出し、それより多いカテゴリは `j` `k` で端まで動くと 1 行ずつ送る。

## 名前で探す

`/` を押すと、見出しの行が検索の欄になる。打った言葉が名前・キーワード・読みのどれかに入っている絵文字が、全カテゴリから 16 個まで出る。カタカナとひらがな、全角と半角の英数は同じに扱う。

- 欄で `<CR>`: 先頭の絵文字を入れる
- 欄で `<Esc>`: ピッカーに戻り、絞り込んだ中から `h` `j` `k` `l` で選ぶ。もう一度 `/` で欄に戻る
- ピッカーで `<Esc>`: 絞り込みをやめる

## skkeleton と一緒に使う

skkeleton が入っていれば:

- 検索の欄でひらがなが有効になる。`ame` と打てば「あめ」で探し、漢字に変換しても(雨)探せる。変換中の `<CR>` は確定に使われるので、入れるにはもう一度押す
- 挿入モードから開くと、閉じた後に skkeleton のモード(ひらがな、カタカナなど)が開く前のまま戻る

## よく使う・前の言葉

- **よく使う**: 一度でも使うと、先頭にこのカテゴリが増え、開いたときはここから始まる。使った回数の多い順(同じ回数なら最近の順)に 16 個まで
- **前の言葉**: カーソルのある行で、カーソルより前に絵文字の名前(「おにぎり」「電車」など)があると、さらに前にこのカテゴリが増え、ここから始まる。カーソルに近い言葉の順に 16 個まで

## 設定

`g:emoji_picker_default_keymap` を false にすると、既定の Alt+e を止める(挿入モードとノーマルモードの両方)。プラグインが読み込まれる前に書く。lazy.nvim なら `init` に書く:

```lua
vim.g.emoji_picker_default_keymap = false
```

自分で Alt+e に何か割り当てていれば、止めなくてもそのモードではそちらが残る。

`g:emoji_picker_history_path` は、よく使う絵文字の回数を残すファイル。既定は `stdpath("data")/emoji-picker/history.json`。消せば最初の状態に戻る:

```lua
vim.g.emoji_picker_history_path = "C:/どこか/history.json"
```

別のキーで開く例(Alt+.):

```lua
vim.keymap.set({ "n", "i" }, "<M-.>", function()
  require("emoji-picker").open()
end, { desc = "絵文字ピッカー" })
```

`<C-o>:EmojiPick` で割り当てると、挿入モードから開いたと判定されない。`<Cmd>EmojiPick<CR>` か、上のように関数で割り当てる。

## 詳しい説明

`:help emoji-picker` に、キー、検索、設定、lazy.nvim での入れ方などをまとめてある。

## ライセンス

本体は [MIT](LICENSE)。

絵文字のデータ(`lua/emoji-picker/data.lua`)は、Unicode Emoji 18.0 と Unicode CLDR release-49 の日本語の注釈から作った。元のデータは `unicode/` にある。© 1991-2026 Unicode, Inc.、[Unicode License v3](unicode/LICENSE.txt)。
