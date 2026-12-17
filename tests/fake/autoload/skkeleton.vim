" smoke.lua 用の偽の skkeleton。ピッカーが使う 2 つの関数だけを、本物と同じ形で持つ。
" 本物と同じく、窓を離れると無効になる。本物での確かめは tests/skkeleton.lua。
let g:fake_skk = get(g:, 'fake_skk', '')

augroup fake_skk
  autocmd!
  autocmd WinLeave * let g:fake_skk = ''
augroup END

function! skkeleton#mode() abort
  return g:fake_skk
endfunction

function! skkeleton#handle(func, opts) abort
  if a:func ==# 'enable'
    let g:fake_skk = 'hira'
  elseif a:func ==# 'handleKey' && a:opts.function ==# 'katakana'
    let g:fake_skk = 'kata'
  endif
endfunction
