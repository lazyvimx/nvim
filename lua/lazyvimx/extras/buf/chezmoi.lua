local prefixes = {
	"create",
	"modify",
	"remove",
	"run",
	"once",
	"onchange",
	"before",
	"after",
	"encrypted",
	"exact",
	"private",
	"readonly",
	"executable",
	"symlink",
	"empty",
}

local function target_name(name)
	for _, prefix in ipairs(prefixes) do
		name = name:gsub("^" .. prefix .. "_", "")
	end
	return (name:gsub("^dot_", "."):gsub("^literal_", ""))
end

local function setup()
	if vim.fn.executable("chezmoi") == 0 then
		return
	end
	local chezmoi = require("lazyvimx.util.chezmoi")
	local root = chezmoi.source_root()
	if not root then
		return
	end

	chezmoi.setup_age(root)
	vim.filetype.add({
		pattern = {
			[".*%.tmpl"] = function(path)
				local dir = vim.uv.fs_realpath(vim.fs.dirname(path))
				local file = vim.uv.fs_realpath(path) or (dir and vim.fs.joinpath(dir, vim.fs.basename(path)))
				if not file or not vim.startswith(file, root .. "/") or not vim.endswith(file, ".tmpl") then
					return
				end
				local relative = file:sub(#root + 2, -6):gsub("[^/]+", target_name)
				local target = vim.fs.joinpath(vim.env.HOME, relative)
				local ft, on_detect = vim.filetype.match({ filename = target })
				return "lazyvimxchezmoi",
					function(buf)
						vim.b[buf].chezmoi_syntax = ft
						if on_detect then
							on_detect(buf)
						end
					end
			end,
		},
	})
end

return {
	"lazyvimx/nvim",
	name = "lazyvimx",
	desc = "Highlight chezmoi templates and edit encrypted sources with external age",
	opts = setup,
}
