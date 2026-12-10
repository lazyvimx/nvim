return {
	"WhoIsSethDaniel/mason-tool-installer.nvim",
	dependencies = { "mason-org/mason.nvim", "mason-org/mason-lspconfig.nvim" },

	opts = function(_, opts)
		local list = opts.ensure_installed or {}
		local seen = {}

		for _, entry in ipairs(list) do
			seen[type(entry) == "table" and entry[1] or entry] = true
		end

		local registry = require("mason-registry")

		local function add(name)
			if name and not seen[name] and registry.is_installed(name) then
				seen[name] = true
				list[#list + 1] = name
			end
		end

		for _, name in ipairs(LazyVim.opts("mason.nvim").ensure_installed or {}) do
			add(name)
		end

		local lsp_packages = require("mason-lspconfig.mappings").get_mason_map().lspconfig_to_package

		if LazyVim.has("nvim-lspconfig") then
			for server, config in pairs(LazyVim.opts("nvim-lspconfig").servers or {}) do
				if config and (type(config) ~= "table" or (config.enabled ~= false and config.mason ~= false)) then
					add(lsp_packages[server])
				end
			end
		end

		for _, server in ipairs(LazyVim.opts("mason-lspconfig.nvim").ensure_installed or {}) do
			add(lsp_packages[server:match("^[^@]+")])
		end

		if LazyVim.has("mason-nvim-dap.nvim") then
			local dap_packages = require("mason-nvim-dap.mappings.source").nvim_dap_to_package
			for _, adapter in ipairs(LazyVim.opts("mason-nvim-dap.nvim").ensure_installed or {}) do
				add(dap_packages[adapter])
			end
		end

		opts.ensure_installed = list
		opts.auto_update = true
	end,
}
