local M = {}

-- Project roots are based on files shared by common uni-app layouts.
function M.get_project_root()
	return vim.fs.root(0, { "package.json", "pages.json" }) or vim.fn.getcwd()
end

function M.is_uni_app_project()
	-- A dependency marker provides a lightweight uni-app project check.
	local root = M.get_project_root()
	local f = io.open(root .. "/package.json", "r")
	if f then
		local content = f:read("*a")
		f:close()
		if content:match("@dcloudio") then
			return true
		end
	end
	-- HBuilderX-created uni-app x projects usually have no package.json.
	return vim.fn.filereadable(root .. "/manifest.json") == 1
end

function M.has_dcloudio_types()
	return vim.fn.isdirectory(M.get_project_root() .. "/node_modules/@dcloudio/types") == 1
end

-- uni-app x single-file component extensions. Idempotent, so every entrypoint
-- can guarantee detection without ordering constraints.
function M.register_filetypes()
	vim.filetype.add({ extension = { uts = "uts", uvue = "uvue" } })
end

-- Start an argv list in a terminal buffer (or toggleterm) rooted at cwd.
function M.run_terminal(cmd, cwd, config)
	if config and config.terminal == "toggleterm" then
		local ok, toggleterm = pcall(require, "toggleterm")
		if ok then
			local parts = {}
			for _, arg in ipairs(cmd) do
				parts[#parts + 1] = vim.fn.shellescape(arg)
			end
			toggleterm.exec(table.concat(parts, " "), nil, nil, nil, cwd)
			return
		end
	end
	vim.cmd("botright new")
	local job = vim.fn.jobstart(cmd, { cwd = cwd, term = true })
	if job <= 0 then
		vim.notify("uni-app.nvim: failed to start " .. cmd[1], vim.log.levels.ERROR)
	end
end

function M.get_pages_json_path()
	-- Support both root-level and src-based pages.json locations.
	local root = M.get_project_root()
	for _, sub in ipairs({ "src/pages.json", "pages.json" }) do
		local p = root .. "/" .. sub
		if vim.fn.filereadable(p) == 1 then
			return p
		end
	end
	return nil
end

return M
