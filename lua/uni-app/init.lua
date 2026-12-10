local M = {}
-- Each integration can be disabled independently through setup options.
M.config = {
	auto_lsp = true,
	auto_snippets = true,
	auto_commands = true,
	conditional_highlight = true,
	-- Highlight .uts/.uvue via treesitter when a parser exists, otherwise fall
	-- back to Neovim's bundled typescript/vue syntax.
	uts_highlight = true,
	terminal = "split",
	-- HBuilderX CLI used by :UniBuildIos and :UniBuildAndroid.
	-- path: the `cli` executable; nil auto-detects PATH and the default
	-- HBuilderX/HBuilderV install locations.
	-- hbuilderx: Linux only, the HBuilderX program started before cli (the
	-- Linux cli only works while HBuilderX runs); nil uses the sibling
	-- executable of `path`.
	cli = {
		path = nil,
		hbuilderx = nil,
		start_timeout = 60,
	},
	pages_schema_url = "https://json.schemastore.org/uni-app-pages.json",
	-- uni-app x language server (uts/uvue). See lua/uni-app/uts_ls.lua.
	uts_ls = {
		enabled = true,
		auto_install = true,
		-- Pull the uts-ls checkout when uni-app.nvim itself is updated.
		auto_update = true,
		-- Serve manifest/pages/tsconfig/package schemas via uts-ls-json.
		json = true,
		path = nil,
		repo = "https://github.com/gvcgo/uts-ls",
		vsix = nil,
	},
}

function M.setup(opts)
	M.config = vim.tbl_deep_extend("force", M.config, opts or {})

	require("uni-app.utils").register_filetypes()

	if M.config.auto_commands then
		require("uni-app.commands").setup(M.config)
	end

	if M.config.conditional_highlight or M.config.uts_highlight then
		require("uni-app.highlight").setup(M.config)
	end

	if M.config.auto_lsp then
		require("uni-app.lsp").setup(M.config)
	end

	if M.config.uts_ls and M.config.uts_ls.enabled then
		require("uni-app.uts_ls").setup(M.config.uts_ls)
	end

	if M.config.auto_snippets and pcall(require, "luasnip") then
		require("uni-app.snippets").setup()
	end

	local utils = require("uni-app.utils")

	-- Mark buffers opened in detected uni-app projects for downstream checks.
	vim.api.nvim_create_autocmd({ "BufReadPost", "BufNewFile" }, {
		group = vim.api.nvim_create_augroup("UniApp", { clear = true }),
		callback = function()
			if utils.is_uni_app_project() then
				vim.b.is_uni_app = true
			end
		end,
	})
end

return M
