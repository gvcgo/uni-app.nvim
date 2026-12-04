local M = {}

-- Prefer treesitter when a parser is available; otherwise reuse the syntax
-- files Neovim bundles for typescript and vue.
local function setup_uts_highlight(bufnr)
	local filetype = vim.bo[bufnr].filetype
	if filetype ~= "uts" and filetype ~= "uvue" then
		return
	end

	local lang = filetype == "uts" and "typescript" or "vue"
	local started = false
	if vim.treesitter and vim.treesitter.language then
		vim.treesitter.language.register(lang, filetype)
		if pcall(vim.treesitter.language.add, lang) then
			started = pcall(vim.treesitter.start, bufnr, lang)
		end
	end
	if started then
		return
	end

	if vim.bo[bufnr].syntax == "" or vim.bo[bufnr].syntax == filetype then
		vim.bo[bufnr].syntax = lang
	end
end

-- Use dedicated groups so users can override the colors independently.
function M.setup(config)
	config = config or {}

	if config.conditional_highlight ~= false then
		vim.api.nvim_set_hl(0, "UniAppConditional", { fg = "#e5c07b", bold = true })
		vim.api.nvim_set_hl(0, "UniAppPlatform", { fg = "#61afef", italic = true })
		vim.api.nvim_create_autocmd("FileType", {
			pattern = { "vue", "javascript", "typescript" },
			group = vim.api.nvim_create_augroup("UniAppHL", { clear = true }),
			callback = function()
				-- matchadd keeps platform markers visible alongside syntax highlighting.
				vim.fn.matchadd("UniAppConditional", "\\(#ifdef\\|#ifndef\\|#endif\\|#if\\|#else\\)")
				vim.fn.matchadd("UniAppPlatform", "\\(MP-WEIXIN\\|MP-ALIPAY\\|H5\\|APP-PLUS\\)")
			end,
		})
	end

	if config.uts_highlight ~= false then
		vim.api.nvim_create_autocmd("FileType", {
			pattern = { "uts", "uvue" },
			group = vim.api.nvim_create_augroup("UniAppUtsHL", { clear = true }),
			callback = function(args)
				setup_uts_highlight(args.buf)
			end,
		})
		setup_uts_highlight(0)
	end
end

return M
