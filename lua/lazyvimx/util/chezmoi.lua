local desc = "Edit encrypted chezmoi sources in place with external age"
local uv = vim.uv

local function chezmoi(command, input)
	local ok, result = pcall(function()
		return vim.system({
			"chezmoi",
			"--no-tty",
			"--no-pager",
			"--debug=false",
			"--use-builtin-age=false",
			command,
		}, { stdin = input, stderr = false, timeout = 30000 }):wait()
	end)
	if ok and result.code == 0 then
		return result.stdout
	end
end

local function source_root()
	local source = vim.trim(chezmoi("source-path") or "")
	return source ~= "" and uv.fs_realpath(source)
end

local function read(path)
	local file = assert(io.open(path, "rb"))
	local data = file:read("*a")
	file:close()
	return assert(data, "Cannot read chezmoi file")
end

local function check_source(path, root)
	local stat = assert(uv.fs_lstat(path))
	local real = assert(uv.fs_realpath(path))
	assert(stat.type == "file" and stat.nlink == 1 and vim.startswith(real, root .. "/"), "Unsafe chezmoi path")
	return stat
end

local function replace(path, root, original, encrypted)
	local stat = check_source(path, root)
	local fd, tmp = uv.fs_mkstemp(path .. ".XXXXXX")
	assert(fd, "Cannot create encrypted file")
	local ok = uv.fs_write(fd, encrypted, 0) == #encrypted and uv.fs_fchmod(fd, stat.mode % 4096) and uv.fs_fsync(fd)
	local closed = uv.fs_close(fd)
	local saved = ok
		and closed
		and pcall(function()
			check_source(path, root)
			assert(read(path) == original, "File changed")
			assert(uv.fs_rename(tmp, path))
		end)
	if not saved then
		uv.fs_unlink(tmp)
		error("Cannot replace chezmoi file safely. Check for external changes.")
	end
end

-- Registers and search history can outlive the buffer. Do not write ShaDa again this session.
local function protect(buf)
	local bo = vim.bo[buf]
	bo.buftype = "acwrite"
	bo.swapfile, bo.undofile, bo.modeline = false, false, false
	vim.b[buf].autoformat = false
	vim.o.shadafile = "NONE"
	vim.b[buf].chezmoi_age = true
end

local function open(args, root, group)
	local buf, path = args.buf, args.match
	local bo = vim.bo[buf]
	local original, target
	bo.modifiable = false
	local writes = { "BufWriteCmd", "FileWriteCmd", "FileAppendCmd" }
	vim.api.nvim_clear_autocmds({ group = group, buffer = buf, event = writes })
	vim.api.nvim_create_autocmd(writes, {
		group = group,
		buffer = buf,
		callback = function(ev)
			assert(
				original and ev.event == "BufWriteCmd" and uv.fs_realpath(ev.match) == target,
				"Only write the original chezmoi file"
			)
			assert(source_root() == root, "chezmoi source changed")
			local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
			local data = table.concat(lines, "\n") .. (bo.endofline and "\n" or "")
			local encrypted = assert(chezmoi("encrypt", data), "chezmoi encryption failed")
			assert(
				(
					vim.startswith(encrypted, "-----BEGIN AGE ENCRYPTED FILE-----")
					or vim.startswith(encrypted, "age-encryption.org/v1\n")
				) and chezmoi("decrypt", encrypted) == data,
				"Cannot verify encrypted chezmoi file"
			)
			replace(path, root, original, encrypted)
			original = encrypted
			bo.modified = false
		end,
	})

	check_source(path, root)
	target = assert(uv.fs_realpath(path))
	local cipher = read(path)
	local data = assert(chezmoi("decrypt", cipher), "chezmoi decryption failed")
	assert(not data:find("\0", 1, true), "Cannot edit binary chezmoi files")
	protect(buf)
	bo.endofline = data:sub(-1) == "\n"
	bo.modifiable = true
	vim.api.nvim_buf_set_lines(buf, 0, -1, false, vim.split(data:gsub("\n$", ""), "\n", { plain = true }))
	-- Skip FileType hooks that could send the plaintext to language servers.
	if pcall(vim.json.decode, data) then
		vim.cmd("noautocmd setlocal filetype=json")
	end
	bo.modified = false
	original = cipher
end

local function setup_age(root)
	local prefix = vim.fn.escape(root, [[*?[]{}\,]]) .. "/"
	local group = vim.api.nvim_create_augroup("LazyVimXChezmoiAge", { clear = false })
	vim.api.nvim_clear_autocmds({ group = group, event = "BufReadCmd" })
	vim.api.nvim_create_autocmd("BufReadCmd", {
		group = group,
		desc = desc,
		pattern = prefix .. [[{.chezmoitemplates/*.age,encrypted_[^/]\+.age,*/encrypted_[^/]\+.age}]],
		callback = function(args)
			open(args, root, group)
		end,
	})
end

return { source_root = source_root, setup_age = setup_age }
