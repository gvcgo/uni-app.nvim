local M = {}

local function project()
	local root = require("uni-app.utils").get_project_root()
	local package_file = root .. "/package.json"
	if vim.fn.filereadable(package_file) ~= 1 and vim.fs.basename(root) == "src" then
		local parent = vim.fs.dirname(root)
		if vim.fn.filereadable(root .. "/pages.json") == 1 and vim.fn.filereadable(parent .. "/package.json") == 1 then
			root = parent
			package_file = root .. "/package.json"
		end
	end
	local file = io.open(package_file, "rb")
	if not file then
		return nil, "No package.json found. HBuilder-style projects need a compatible HBuilder toolchain; UniRun runs npm scripts only."
	end
	local content = file:read("*a")
	file:close()
	local ok, package = pcall(vim.json.decode, content)
	if not ok or type(package) ~= "table" then
		return nil, "Cannot parse " .. package_file
	end
	return { root = root, scripts = type(package.scripts) == "table" and package.scripts or {} }
end

local function platforms(scripts, prefix)
	local result = {}
	for script, command in pairs(scripts) do
		if type(script) == "string" and type(command) == "string" then
			local platform = script:match("^dev:(.+)$")
			if platform and not platform:find("%s") and vim.startswith(platform, prefix or "") then
				result[#result + 1] = platform
			end
		end
	end
	table.sort(result)
	return result
end

function M.complete(prefix)
	local info = project()
	return info and platforms(info.scripts, prefix) or {}
end

function M.start(platform, config)
	local info, err = project()
	if not info then
		return vim.notify("UniRun: " .. err, vim.log.levels.ERROR)
	end
	platform = platform ~= "" and platform or "h5"
	local script = "dev:" .. platform
	if type(info.scripts[script]) ~= "string" then
		local available = platforms(info.scripts)
		local hint = #available > 0 and ("Available platforms: " .. table.concat(available, ", "))
			or "No dev: scripts found. HBuilder-style projects need a compatible HBuilder toolchain."
		return vim.notify("UniRun: Missing npm script " .. script .. ". " .. hint, vim.log.levels.ERROR)
	end
	if vim.fn.executable("npm") ~= 1 then
		return vim.notify("UniRun: npm not found", vim.log.levels.ERROR)
	end
	require("uni-app.utils").run_terminal({ "npm", "run", script }, info.root, config)
end

return M
