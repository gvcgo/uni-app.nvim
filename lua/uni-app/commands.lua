local M = {}
function M.setup(config)
	local utils = require("uni-app.utils")

	vim.api.nvim_create_user_command("UniCreate", function()
		require("uni-app.create").start()
	end, {})

	vim.api.nvim_create_user_command("UniPage", function(opts)
		require("uni-app.page").create(opts.args)
	end, { nargs = 1 })

	vim.api.nvim_create_user_command("UniRun", function(opts)
		require("uni-app.run").start(opts.args, config)
	end, {
		nargs = "?",
		complete = function(arg)
			return require("uni-app.run").complete(arg)
		end,
	})

	vim.api.nvim_create_user_command("UniBuildIos", function()
		require("uni-app.build").build("ios", config)
	end, {})

	vim.api.nvim_create_user_command("UniBuildAndroid", function()
		require("uni-app.build").build("android", config)
	end, {})

	vim.api.nvim_create_user_command("UniCheck", function()
		local root = utils.get_project_root()
		local r =
			{ utils.is_uni_app_project() and "✅ uni-app project detected" or "❌ uni-app project not detected" }

		-- @dcloudio/types is a Vue/uni-app dependency; uni-app x gets its types
		-- from the language server's builtin-dts.
		if vim.fn.filereadable(root .. "/package.json") == 1 then
			table.insert(
				r,
				utils.has_dcloudio_types() and "✅ @dcloudio/types installed" or "⚠️ @dcloudio/types missing"
			)
		end

		-- Support both current and legacy Neovim LSP client APIs.
		local get_clients = vim.lsp.get_clients or vim.lsp.get_active_clients
		local vue_ls, uts_ls, uts_json = false, false, false
		for _, c in ipairs(get_clients({ bufnr = 0 })) do
			if c.name == "vue_ls" then
				vue_ls = true
			elseif c.name == "uts-ls" then
				uts_ls = true
			elseif c.name == "uts-ls-json" then
				uts_json = true
			end
		end

		table.insert(r, vue_ls and "✅ Vue language server active" or "⚠️ Vue language server inactive")

		local uts_ok, uts = pcall(require, "uni-app.uts_ls")
		if uts_ok then
			table.insert(
				r,
				uts.is_installed() and "✅ uts-ls installed" or "⚠️ uts-ls not installed (:UniUtsLsInstall)"
			)
			if vim.bo.filetype == "uts" or vim.bo.filetype == "uvue" then
				table.insert(r, uts_ls and "✅ uts-ls active" or "⚠️ uts-ls inactive")
			elseif vim.bo.filetype == "json" or vim.bo.filetype == "jsonc" then
				if uts.json_available() then
					table.insert(r, uts_json and "✅ uts-ls-json active" or "⚠️ uts-ls-json inactive")
				elseif not (config and config.uts_ls and config.uts_ls.json == false) then
					table.insert(r, "⚠️ uts-ls-json missing (:UniUtsLsInstall)")
				end
			end
		end

		vim.notify("UniApp Check:\n" .. table.concat(r, "\n"), vim.log.levels.INFO, { timeout = 8000 })
	end, {})
end

return M
