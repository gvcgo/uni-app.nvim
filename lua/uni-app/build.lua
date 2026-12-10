local M = {}

-- `cli launch <platform> --compile true` compiles the project code for the
-- platform and exits; it neither needs a device nor uploads anything.
local platforms = { ios = "app-ios", android = "app-android" }

local function executable(path)
	if path and path ~= "" and vim.fn.executable(path) == 1 then
		return path
	end
end

local function configured_path(config, key)
	local value = config and config.cli and config.cli[key]
	if not value then
		return nil
	end
	local path = executable(vim.fn.expand(value))
	if not path then
		return nil, string.format("cli.%s is not executable: %s", key, value)
	end
	return path
end

-- Default cli locations; HBuilderV ships cli under Resources/app/bin.
local function bundled_cli()
	if vim.fn.has("mac") == 1 then
		return {
			"/Applications/HBuilderX.app/Contents/MacOS/cli",
			"/Applications/HBuilderX-Alpha.app/Contents/MacOS/cli",
			"/Applications/HBuilderV.app/Contents/Resources/app/bin/cli",
		}
	elseif vim.fn.has("win32") == 1 then
		return { "C:/Program Files/HBuilderX/cli.exe", "C:/Program Files (x86)/HBuilderX/cli.exe" }
	end
	return {}
end

function M.cli_path(config)
	local path, err = configured_path(config, "path")
	if path or err then
		return path, err
	end
	local on_path = vim.fn.exepath("cli")
	if on_path ~= "" then
		return on_path
	end
	for _, candidate in ipairs(bundled_cli()) do
		if executable(candidate) then
			return candidate
		end
	end
	return nil, "HBuilderX cli not found; set cli.path in setup()"
end

-- The Linux cli only talks to a running HBuilderX; the program is a sibling of
-- the cli in the downloaded package. macOS and Windows start HBuilder on
-- demand, so no separate program is needed there.
function M.hbuilderx_path(config)
	local path, err = configured_path(config, "hbuilderx")
	if path or err then
		return path, err
	end
	if vim.fn.has("linux") ~= 1 then
		return nil
	end
	local cli = M.cli_path(config)
	if not cli then
		return nil
	end
	return executable(vim.fs.dirname(cli) .. "/HBuilderX")
end

local function quote(value)
	return vim.fn.shellescape(value)
end

-- Linux: `cli` fails until HBuilderX runs, so start it once and wait for the
-- cli to answer before running the build in the same terminal.
local function linux_command(cli, hbuilderx, timeout, args)
	local command = { quote(cli) }
	for _, arg in ipairs(args) do
		command[#command + 1] = quote(arg)
	end
	local script = table.concat({
		string.format("if ! %s version >/dev/null 2>&1; then", quote(cli)),
		string.format("\tnohup %s >/dev/null 2>&1 &", quote(hbuilderx)),
		"\tn=0",
		string.format(
			"\twhile [ \"$n\" -lt %d ] && ! %s version >/dev/null 2>&1; do",
			timeout,
			quote(cli)
		),
		"\t\tn=$((n+1)); sleep 1",
		"\tdone",
		"fi",
		"exec " .. table.concat(command, " "),
	}, "\n")
	return { "sh", "-c", script }
end

-- Returns the argv used to compile the project, or nil and an error message.
function M.command(platform, root, config)
	local sub = platforms[platform]
	if not sub then
		return nil, "unknown platform: " .. tostring(platform)
	end
	local cli, err = M.cli_path(config)
	if not cli then
		return nil, err
	end
	local args = { "launch", sub, "--compile", "true", "--project", root }
	if vim.fn.has("linux") ~= 1 then
		return vim.list_extend({ cli }, args)
	end
	local hbuilderx, hbx_err = M.hbuilderx_path(config)
	if hbx_err then
		return nil, hbx_err
	end
	if not hbuilderx then
		return vim.list_extend({ cli }, args)
	end
	local timeout = (config and config.cli and config.cli.start_timeout) or 60
	return linux_command(cli, hbuilderx, timeout, args)
end

-- publish takes the project root, not the src/ directory holding pages.json.
local function project_root()
	local utils = require("uni-app.utils")
	local root = utils.get_project_root()
	if vim.fs.basename(root) == "src" and vim.fn.filereadable(vim.fs.dirname(root) .. "/package.json") == 1 then
		root = vim.fs.dirname(root)
	end
	return root
end

function M.build(platform, config)
	local utils = require("uni-app.utils")
	if not utils.is_uni_app_project() then
		return vim.notify(
			"UniBuild: not a uni-app project (manifest.json or @dcloudio dependency not found)",
			vim.log.levels.ERROR
		)
	end
	local root = project_root()
	local cmd, err = M.command(platform, root, config)
	if not cmd then
		return vim.notify("UniBuild: " .. err, vim.log.levels.ERROR)
	end
	utils.run_terminal(cmd, root, config)
end

return M
