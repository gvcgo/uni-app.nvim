local M = {}
local uv = vim.uv

local templates = {
	["uni-app"] = { archive = "default.zip", file = "App.vue" },
	["uni-app x"] = { archive = "default-x.zip", file = "App.uvue" },
}

local function fail(message)
	vim.notify("UniCreate: " .. message, vim.log.levels.ERROR)
end

local function initialize(path, name)
	local manifest = path .. "/manifest.json"
	local ok, lines = pcall(vim.fn.readfile, manifest)
	if not ok then
		return nil, "Cannot read template manifest: " .. tostring(lines)
	end

	local found_name, found_appid = false, false
	for i, line in ipairs(lines) do
		if not found_name and line:match('^[\t ]*"name"%s*:') then
			local updated, count = line:gsub('^([\t ]*)"name"%s*:%s*".-"%s*,', function(indent)
				return indent .. '"name": ' .. vim.json.encode(name) .. ","
			end, 1)
			lines[i], found_name = updated, count == 1
		elseif not found_appid and line:match('^[\t ]*"appid"%s*:') then
			local updated, count = line:gsub('^([\t ]*)"appid"%s*:%s*".-"%s*,', '%1"appid": "",', 1)
			lines[i], found_appid = updated, count == 1
		end
	end
	if not found_name or not found_appid then
		return nil, "Template manifest is missing a name or appid field"
	end
	local written, result = pcall(vim.fn.writefile, lines, manifest)
	if not written or result ~= 0 then
		return nil, "Cannot update template manifest: " .. tostring(result)
	end
	return true
end

local function create(archive, template, parent, name)
	local destination = parent .. "/" .. name
	local temp, err = uv.fs_mkdtemp(parent .. "/.uni-app-XXXXXX")
	if not temp then
		return fail("Cannot create temporary directory: " .. tostring(err))
	end

	local function cleanup(message)
		vim.fn.delete(temp, "rf")
		if message then
			fail(message)
		end
	end

	vim.system({ "unzip", "-Z", "-1", archive }, { text = true }, function(list)
		vim.schedule(function()
			if list.code ~= 0 then
				return cleanup("Cannot list template: " .. (list.stderr or ""))
			end
			for entry in (list.stdout or ""):gmatch("[^\r\n]+") do
				if entry:match("^/") or entry:match("^%a:") or entry:find("\\", 1, true) then
					return cleanup("Unsafe path in template: " .. entry)
				end
				for part in entry:gmatch("[^/]+") do
					if part == ".." then
						return cleanup("Unsafe path in template: " .. entry)
					end
				end
			end
			vim.system({ "unzip", "-Z", "-l", archive }, { text = true }, function(details)
				vim.schedule(function()
					if details.code ~= 0 then
						return cleanup("Cannot inspect template: " .. (details.stderr or ""))
					end
					if ("\n" .. (details.stdout or "")):match("\nl[rwxstST%-]+%s") then
						return cleanup("Template contains a symbolic link")
					end
					vim.system({ "unzip", "-q", archive, "-d", temp }, { text = true }, function(result)
						vim.schedule(function()
							if result.code ~= 0 then
								return cleanup("Cannot extract template: " .. (result.stderr or ""))
							end
							local ok, init_err = initialize(temp, name)
							if not ok then
								return cleanup(init_err)
							end
							local reserved, reserve_err = uv.fs_mkdir(destination, 448)
							if not reserved then
								return cleanup("Cannot create destination (it may already exist): " .. tostring(reserve_err))
							end
							local moved, move_err = uv.fs_rename(temp, destination)
							if not moved then
								uv.fs_rmdir(destination)
								return cleanup("Cannot move project into place: " .. tostring(move_err))
							end
							vim.notify("Project created: " .. destination, vim.log.levels.INFO)
							vim.ui.select({ "Open project", "Keep current buffer" }, { prompt = "Project created" }, function(choice)
								if choice == "Open project" then
									vim.cmd.edit(vim.fn.fnameescape(destination .. "/" .. template.file))
								end
							end)
						end)
					end)
				end)
			end)
		end)
	end)
end

function M.start()
	if vim.fn.executable("unzip") ~= 1 then
		return fail("unzip is required")
	end
	local template_dir = "templates/uni-app.nvim/"
	vim.ui.select({ "uni-app", "uni-app x" }, { prompt = "Project type" }, function(kind)
		if not kind then
			return
		end
		local template = templates[kind]
		local archive = vim.api.nvim_get_runtime_file(template_dir .. template.archive, false)[1]
		if not archive then
			return fail("Bundled template not found: " .. template_dir .. template.archive)
		end
		vim.ui.input({ prompt = "Project name: " }, function(name)
			if not name then
				return
			end
			if name == "" or name == "." or name == ".." or name:find("[/\\%c]") then
				return fail("Invalid project name")
			end
			vim.ui.input({ prompt = "Parent directory: ", default = vim.fn.getcwd(), completion = "dir" }, function(parent)
				if not parent then
					return
				end
				parent = vim.fs.normalize(vim.fn.fnamemodify(vim.fn.expand(parent), ":p"))
				if vim.fn.isdirectory(parent) ~= 1 then
					return fail("Parent directory does not exist: " .. parent)
				end
				create(archive, template, parent, name)
			end)
		end)
	end)
end

return M
