" Resolve paths before tests change the current directory.
let g:cmake_tools_root = fnamemodify(expand('<sfile>:p'), ':h:h')
execute 'set runtimepath+=' . fnameescape(g:cmake_tools_root)
