-- Run from the repository root with nvim --headless -u NONE -l tests/chezmoi.lua
-- Set LAZY_PATH to a local lazy.nvim checkout to exercise the single import.
local root = vim.fn.tempname()
local source = root .. "/source tree"
local dir = source .. "/home/.chezmoitemplates"
local file = dir .. "/hosts.age"
local config = root .. "/.config/chezmoi/chezmoi.toml"
vim.fn.mkdir(dir, "p", 448)
vim.fn.mkdir(vim.fs.dirname(config), "p", 448)
vim.env.HOME = root
vim.env.XDG_CONFIG_HOME = root .. "/.config"
vim.env.XDG_DATA_HOME = root .. "/data"
vim.env.XDG_CACHE_HOME = root .. "/cache"
vim.env.XDG_STATE_HOME = root .. "/state"
local repo = vim.fn.getcwd()
vim.opt.rtp:prepend(repo)
vim.cmd.cd(vim.fn.fnameescape(root))

local function run(argv, input)
	local result = vim.system(argv, { stdin = input }):wait()
	assert(result.code == 0, argv[1] .. " failed")
	return vim.trim(result.stdout)
end

local function edit(path)
	vim.cmd.edit(vim.fn.fnameescape(path))
end

local function read(path)
	return table.concat(vim.fn.readfile(path, "b"), "\n")
end

local function setup()
	local module = "lazyvimx.extras.buf.chezmoi"
	local imports = {}
	for _, spec in ipairs(require("lazyvimx.extras.core.extras")) do
		assert(not imports[spec.import], "duplicate import: " .. spec.import)
		imports[spec.import] = true
		if spec.import:find("chezmoi", 1, true) then
			assert(spec.import == module, "unexpected chezmoi import")
		end
	end
	assert(imports[module], "missing chezmoi import")
	if vim.env.LAZY_PATH then
		vim.o.loadplugins = true
		vim.opt.rtp:prepend(vim.env.LAZY_PATH)
		require("lazy").setup({
			{ dir = repo, name = "lazyvimx", lazy = false, opts = {} },
			{ import = module },
		}, { install = { missing = false }, change_detection = { enabled = false } })
	else
		require(module).opts()
	end
end

local function check(row, token, pattern)
	local col = assert(vim.fn.getline(row):find(token, 1, true), "missing token " .. token)
	local id = vim.fn.synID(row, col, 1)
	local group = vim.fn.synIDattr(id, "name")
	assert(group:match(pattern), vim.fn.expand("%") .. ": " .. token .. " got " .. group)
	assert(vim.fn.synIDattr(vim.fn.synIDtrans(id), "name") ~= "", "missing highlight for " .. token)
end

local function templates()
	local home = source .. "/home/"
	local action = "{{- if eq .chezmoi.os $os -}}"
	local outside = source .. "/outside.yaml.tmpl"
	vim.fn.writefile({ action }, outside)
	edit(outside)
	local default = vim.bo.filetype
	vim.cmd.bwipeout()
	vim.o.shadafile = root .. "/test.shada"
	setup()
	edit(outside)
	assert(vim.bo.filetype == default and not vim.b.chezmoi_syntax, "unrelated template changed")
	vim.fn.writefile({ "key: value" }, home .. "ordinary.yaml")
	edit(home .. "ordinary.yaml")
	assert(vim.bo.filetype == "yaml", "normal YAML changed")
	for _, case in ipairs({
		{ "private_config.yaml.tmpl", 'key: "', "key", "^yaml" },
		{ "run_once_before_install.sh.tmpl", 'export VALUE="', "export", "^sh" },
		{ "dot_zshrc.tmpl", 'export VALUE="', "export", "^zsh" },
		{ "private_readonly_dot_zshrc.tmpl", 'export VALUE="', "export", "^zsh" },
		{ ".chezmoitemplates/part.tmpl", "" },
	}) do
		local path = home .. case[1]
		vim.fn.writefile({
			case[2] .. action .. (case[3] and '"' or ""),
			"{{- /* comment */ -}}",
			'{{ else }}{{ includeTemplate "part" }}{{ end }}',
			"{{ if true }}{{ $a := 0.3 }}{{ end }}",
		}, path)
		edit(path)
		if case[3] then
			check(1, case[3], case[4])
		end
		check(1, "{{-", "chezmoiDelimiter")
		check(1, "-}}", "chezmoiDelimiter")
		check(1, "if", "chezmoiKeyword")
		check(1, "eq", "chezmoiFunction")
		check(1, ".chezmoi.os", "chezmoiVariable")
		check(1, "$os", "chezmoiVariable")
		check(2, "comment", "chezmoiComment")
		check(3, "else", "chezmoiKeyword")
		check(3, "includeTemplate", "chezmoiFunction")
		check(3, "end", "chezmoiKeyword")
		check(4, "true", "chezmoiConstant")
		check(4, ".3", "chezmoiNumber")
		vim.cmd.bwipeout()
		vim.fn.delete(path)
	end
	edit(home .. "new.yaml.tmpl")
	assert(vim.b.chezmoi_syntax == "yaml", "new template not detected")
end

local function test_yanks(initial)
	local ordinary = root .. "/ordinary"
	vim.fn.writefile({ initial }, ordinary)
	local clip, writes, events
	local function copy(lines, kind)
		clip = { lines, kind }
		writes = writes + 1
	end
	local function paste()
		return clip
	end
	vim.g.clipboard = {
		name = "InMemory",
		copy = { ["+"] = copy, ["*"] = copy },
		paste = { ["+"] = paste, ["*"] = paste },
		cache_enabled = 0,
	}
	assert(vim.fn["provider#clipboard#Executable"]() == "InMemory", "unexpected clipboard provider")
	local hook = vim.api.nvim_create_autocmd("TextYankPost", {
		callback = function()
			events = events + 1
		end,
	})
	local ignore = vim.o.eventignore
	for _, mode in ipairs({ "unnamedplus", "" }) do
		vim.o.clipboard = mode
		for _, path in ipairs({ ordinary, file }) do
			for _, visual in ipairs({ false, true }) do
				clip, writes, events = { { "previous" }, "v" }, 0, 0
				edit(path)
				assert(vim.o.clipboard == mode and vim.o.eventignore == ignore, "yank settings changed")
				vim.cmd(visual and "normal! gg0v4ly" or "normal! ggyy")
				local expected = visual and initial:sub(1, 5) or initial .. "\n"
				assert(events == 1, "missing or duplicate TextYankPost")
				assert(vim.fn.getreg('"') == expected and vim.fn.getreg("0") == expected, "wrong yank registers")
				assert(writes == (mode == "" and 0 or 1), "unexpected clipboard writes")
				assert(vim.fn.getreg("+") == (mode == "" and "previous" or expected), "wrong clipboard")
				vim.cmd.enew()
				assert(vim.o.clipboard == mode and vim.o.eventignore == ignore, "settings changed on leave")
				vim.cmd("normal! p")
				local lines = vim.api.nvim_buf_get_lines(0, 0, -1, false)
				assert(vim.deep_equal(lines, visual and { expected } or { "", initial }), "wrong paste after switch")
				vim.cmd("bwipeout!")
			end
		end
	end
	vim.api.nvim_del_autocmd(hook)
end

local function test()
	local key = root .. "/identity"
	run({ "age-keygen", "-pq", "-o", key })
	local recipient = run({ "age-keygen", "-y", key })
	assert(recipient:match("^age1pq"), "expected PQ recipient")
	vim.fn.writefile({ "home" }, source .. "/.chezmoiroot")
	vim.fn.writefile({
		'sourceDir = "' .. source .. '"',
		'encryption = "age"',
		"[age]",
		'identity = "' .. key .. '"',
		'recipient = "' .. recipient .. '"',
	}, config)
	assert(run({ "chezmoi", "source-path" }) == dir:match("(.+)/%.chezmoitemplates"), "wrong source")
	local initial = '{"test":"fixture"}'
	local changed = '{"test":"edited"}'
	local cipher = run({ "chezmoi", "encrypt", "--use-builtin-age=false" }, initial)
	vim.fn.writefile(vim.split(cipher, "\n"), file)
	vim.fn.setfperm(file, "rw-r-----")
	local before = read(file)
	local child = vim.system({
		vim.v.progpath,
		"--headless",
		"-u",
		"NONE",
		"--cmd",
		"lua vim.opt.rtp:prepend(vim.env.TEST_REPO); require('lazyvimx.extras.buf.chezmoi').opts()",
		file,
		"-c",
		"if &ft != 'json' || &modified || &swapfile || &undofile | cquit | endif",
		"-c",
		"normal! yy",
		"-c",
		"normal! dd",
		"-c",
		"q!",
	}, { env = { TEST_REPO = repo, NVIM_LOG_FILE = root .. "/log" } }):wait()
	assert(child.code == 0 and read(file) == before, "startup or :q! failed")
	assert(not (child.stdout .. child.stderr):find(initial, 1, true), "child output leaked")
	for _, path in ipairs(vim.fn.glob(root .. "/**/*", false, true)) do
		if vim.fn.filereadable(path) == 1 then
			assert(not read(path):find(initial, 1, true), "plaintext persisted")
		end
	end
	vim.o.backup, vim.o.writebackup, vim.o.undofile = true, true, true
	vim.cmd("filetype on")
	vim.cmd("syntax enable")
	templates()

	local nested = source .. "/home/encrypted_folder"
	vim.fn.mkdir(nested)
	vim.fn.writefile({ "other" }, nested .. "/foreign.age")
	edit(nested .. "/foreign.age")
	assert(vim.bo.buftype == "", "foreign age file captured")
	assert(vim.o.shadafile == root .. "/test.shada", "ShaDa disabled before opening a secret")
	vim.fn.writefile(vim.split(cipher, "\n"), nested .. "/encrypted_hosts.age")
	edit(nested .. "/encrypted_hosts.age")
	assert(vim.bo.buftype == "acwrite", "nested encrypted file skipped")
	assert(vim.o.shadafile == "NONE", "ShaDa enabled after opening a secret")
	assert(not pcall(vim.cmd, "saveas copy") and vim.fn.filereadable("copy") == 0, "saveas leaked")
	vim.cmd("bwipeout!")
	local link = dir .. "/link.age"
	assert(vim.uv.fs_symlink(file, link))
	assert(not pcall(edit, link), "symlink accepted")
	vim.cmd("bwipeout!")
	assert(vim.uv.fs_unlink(link))

	local outside = root .. "/outside.age"
	vim.fn.writefile({ "untouched" }, outside)
	edit(outside)
	assert(vim.api.nvim_get_current_line() == "untouched" and vim.bo.buftype == "", "outside file captured")

	test_yanks(initial)
	edit(file)
	assert(
		vim.uv.fs_realpath(vim.api.nvim_buf_get_name(0)) == vim.uv.fs_realpath(file) and vim.bo.filetype == "json",
		"expected JSON in original buffer"
	)
	assert(not vim.bo.modified and not vim.bo.swapfile and not vim.bo.undofile, "unsafe buffer defaults")
	assert(
		vim.api.nvim_get_current_line() == initial and vim.o.shadafile == "NONE",
		"unexpected content or ShaDa enabled"
	)
	vim.api.nvim_set_current_line(changed)
	vim.cmd("bwipeout!")
	assert(vim.o.shadafile == "NONE", "ShaDa restored after closing a secret")
	assert(read(file) == before, "discard changed the file")

	edit(file)
	vim.cmd("edit!")
	vim.api.nvim_buf_set_lines(0, 0, -1, false, { "{", "}" })
	assert(not pcall(vim.cmd, "1write copy") and vim.fn.filereadable("copy") == 0, "range write leaked")
	vim.api.nvim_buf_set_lines(0, 0, -1, false, { changed })
	for _, cmd in ipairs({ "write copy", "1write copy", "write >> copy" }) do
		assert(not pcall(vim.cmd, cmd) and vim.fn.filereadable("copy") == 0, "unsafe write succeeded")
	end
	assert(vim.uv.fs_rename(key, key .. ".off"))
	assert(not pcall(vim.cmd.write) and vim.bo.modified, "write without identity succeeded")
	assert(read(file) == before and vim.api.nvim_get_current_line() == changed, "failed write lost edits")
	assert(vim.uv.fs_rename(key .. ".off", key))
	local settings = vim.fn.readfile(config)
	vim.fn.writefile({ 'sourceDir = "' .. nested .. '"', unpack(settings, 2) }, config)
	assert(not pcall(vim.cmd.write) and vim.bo.modified and read(file) == before, "source change ignored")
	vim.fn.writefile({ settings[1], 'encryption = "age"', "[age]", 'recipient = "invalid"' }, config)
	assert(not pcall(vim.cmd.write) and vim.bo.modified and read(file) == before, "invalid recipient accepted")
	vim.fn.writefile(settings, config)
	local inode = vim.uv.fs_stat(file).ino
	vim.cmd.write()
	assert(not vim.bo.modified and vim.uv.fs_stat(file).ino ~= inode, "write did not replace file")
	assert(
		vim.fn.getfperm(file) == "rw-r-----" and not read(file):find(changed, 1, true),
		"unsafe file content or mode"
	)
	assert(run({ "age", "-d", "-i", key, file }) == changed, "wrong decrypted data")
	assert(#vim.fn.readdir(dir) == 1, "unexpected file left behind")
	vim.api.nvim_set_current_line(initial)
	vim.cmd.write()
	assert(run({ "age", "-d", "-i", key, file }) == initial, "second write failed")
	vim.api.nvim_set_current_line(changed)
	vim.fn.writefile({ "external" }, file, "b")
	assert(not pcall(vim.cmd, "write!") and vim.bo.modified and read(file) == "external", "external change overwritten")
	assert(#vim.fn.readdir(dir) == 1, "failed write left a temporary file")
	vim.cmd("bwipeout!")
	assert(not pcall(edit, file), "invalid ciphertext accepted")
	assert(not pcall(vim.cmd, "write!") and read(file) == "external", "invalid ciphertext overwritten")
end

local ok, err = pcall(test)
vim.fn.delete(root, "rf")
assert(ok, err)
print("chezmoi passed")
