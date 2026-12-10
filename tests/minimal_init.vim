" Resolve paths before tests change the current directory.
let s:root = fnamemodify(expand('<sfile>:p'), ':h:h')
execute 'set runtimepath+=' . fnameescape(s:root)
execute 'set runtimepath+=' . fnameescape(s:root . '/deps/plenary.nvim')
runtime! plugin/plenary.vim
