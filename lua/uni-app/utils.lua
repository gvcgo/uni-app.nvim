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
