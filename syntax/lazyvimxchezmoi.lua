-- Keep the template filetype separate so a target parser cannot replace the overlay.
local syntax = vim.b.chezmoi_syntax
if syntax and syntax ~= "lazyvimxchezmoi" then
	vim.cmd.runtime({ "syntax/" .. syntax .. ".*", bang = true })
end

vim.cmd([[
	syntax case match
	syntax region chezmoiAction matchgroup=chezmoiDelimiter start=/{{-\?/ end=/-\?}}/ containedin=ALLBUT,chezmoiAction,chezmoiComment,chezmoiString contains=chezmoiKeyword,chezmoiFunction,chezmoiVariable,chezmoiString,chezmoiConstant,chezmoiNumber
	syntax match chezmoiFunction /[[:alpha:]_][[:alnum:]_]*/ contained
	syntax keyword chezmoiKeyword if else end range with define template block break continue contained
	syntax match chezmoiVariable /[$.][[:alnum:]_.]*/ contained
	syntax keyword chezmoiConstant true false nil contained
	syntax match chezmoiNumber /\d\+\%(\.\d\+\)\?/ contained
	syntax region chezmoiString start=/"/ skip=/\\./ end=/"/ contained
	syntax region chezmoiString start=/`/ end=/`/ contained
	syntax region chezmoiComment start=+{{\%(-\s\+\)\?/\*+ end=+\*/\s*-\?}}+ containedin=ALLBUT,chezmoiAction,chezmoiString,chezmoiComment
	highlight default link chezmoiDelimiter PreProc
	highlight default link chezmoiKeyword Conditional
	highlight default link chezmoiFunction Function
	highlight default link chezmoiVariable Identifier
	highlight default link chezmoiConstant Constant
	highlight default link chezmoiNumber Number
	highlight default link chezmoiString String
	highlight default link chezmoiComment Comment
]])
vim.b.current_syntax = "lazyvimxchezmoi"
