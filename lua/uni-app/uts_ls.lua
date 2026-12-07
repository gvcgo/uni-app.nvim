local M = {}

-- uts-ls is a source checkout, not a released binary: it needs a git clone,
-- its npm dependencies, and the DCloud language services extracted from a vsix.
local DEFAULTS = {
	enabled = true,
	auto_install = true,
	-- Refresh the checkout once after uni-app.nvim itself changes.
	auto_update = true,
	-- uts-ls-json handles manifest/pages/tsconfig/package schemas.
	json = true,
	path = nil,
	repo = "https://github.com/gvcgo/uts-ls",
	vsix = nil,
}

M._opts = DEFAULTS
M._root = nil
M._installing = false
M._install_failed = false
M._configured = false
M._warned_missing = false
M._warned_json = false
M._pull_error = nil

local function notify(msg, level, timeout)
	vim.notify("[uni-app.nvim] " .. msg, level or vim.log.levels.INFO, timeout and { timeout = timeout } or nil)
end

local function plugin_root()
	local source = debug.getinfo(1, "S").source
	if source:sub(1, 1) == "@" then
		source = source:sub(2)
	end
	return vim.fn.fnamemodify(source, ":h:h:h")
end

-- Identify the plugin revision. Any commit counts as an update; a non-git
-- install falls back to this file's mtime.
local function plugin_revision()
	local root = plugin_root()
	if vim.system then
		local ok, result = pcall(function()
			return vim.system({ "git", "-C", root, "rev-parse", "HEAD" }, { text = true }):wait(1000)
		end)
		if ok and result and result.code == 0 then
			local rev = vim.trim(result.stdout or "")
			if rev ~= "" then
				return rev
			end
		end
	end
	local stat = vim.uv.fs_stat(root .. "/lua/uni-app/uts_ls.lua")
	return stat and tostring(stat.mtime.sec) or nil
end

local function revision_file()
	return vim.fn.stdpath("state") .. "/uni-app.nvim/plugin-rev"
end

-- Keep the checkout path alongside the revision so switching uts_ls.path
-- still triggers an update for the new checkout.
local function read_revision()
	local f = io.open(revision_file(), "r")
	if not f then
		return nil
	end
	local data = f:read("*a")
	f:close()
	local rev, root = data:match("^(%S+)\n(.-)\n?$")
	return rev, root
end

local function write_revision(root, rev)
	local path = revision_file()
	vim.fn.mkdir(vim.fn.fnamemodify(path, ":h"), "p")
	local f = io.open(path, "w")
	if not f then
		return
	end
	f:write(rev .. "\n" .. root .. "\n")
	f:close()
end

local function is_file(path)
	return vim.fn.filereadable(path) == 1
end

local function is_dir(path)
	return vim.fn.isdirectory(path) == 1
end

local function has_cmd(name)
	return vim.fn.executable(name) == 1
end

local function output_of(result)
	local text = vim.trim((result.stderr or "") .. (result.stdout or ""))
	if #text > 2000 then
		text = text:sub(-2000)
	end
	return text ~= "" and text or ("exit code " .. tostring(result.code))
end

-- Run asynchronously and always deliver the result on the main loop.
local function run(cmd, cwd, on_done)
	local ok, err = pcall(vim.system, cmd, { cwd = cwd, text = true }, function(result)
		vim.schedule(function()
			on_done(result)
		end)
	end)
	if not ok then
		vim.schedule(function()
			on_done({ code = -1, stderr = tostring(err) })
		end)
	end
end

-- extract.sh only unpacks a local file, so URLs are downloaded once into cache.
local function download_vsix(url, done)
	if not (has_cmd("curl") or has_cmd("wget")) then
		return done(false, "curl or wget is required to download the vsix")
	end
	local dir = vim.fn.stdpath("cache") .. "/uni-app.nvim"
	vim.fn.mkdir(dir, "p")
	local name = (url:match("^[^?#]*") or url):match("([^/]+)$")
	if not name or not name:match("%.vsix$") then
		name = "dcloud-ide.hbuilderx-language-services.vsix"
	end
	local dest = dir .. "/" .. name
	local stat = vim.uv.fs_stat(dest)
	if stat and stat.size > 0 then
		return done(true, dest)
	end

	local cmd = has_cmd("curl") and { "curl", "-fsSL", "--retry", "2", "-o", dest, url }
		or { "wget", "-q", "-O", dest, url }
	notify("Downloading vsix from " .. url)
	run(cmd, nil, function(result)
		local downloaded = vim.uv.fs_stat(dest)
		if result.code ~= 0 or not downloaded or downloaded.size == 0 then
			pcall(vim.uv.fs_unlink, dest)
			return done(false, "vsix download failed: " .. output_of(result))
		end
		done(true, dest)
	end)
end

function M.get_root()
	return M._root or M._opts.path or vim.env.UTS_LS_ROOT or (vim.fn.stdpath("data") .. "/uts-ls")
end

-- Split readiness into stages so a failed install can resume where it stopped.
function M.status(root)
	root = root or M.get_root()
	local status = {
		repo = is_dir(root .. "/.git"),
		launcher = is_file(root .. "/bin/uts-ls"),
		deps = is_file(root .. "/node_modules/typescript-language-server/lib/cli.mjs"),
		runtime = is_dir(root .. "/runtime/extension/jsservice/out/tsplugins/node_modules"),
		runtime_ts = is_file(root .. "/runtime-ts/lib/tsserver.js"),
		json_launcher = is_file(root .. "/bin/uts-ls-json"),
		json_server = is_file(root .. "/json-server.js"),
		json_runtime = is_file(root .. "/runtime/extension/jsonservice/out/server/server.js"),
		json_core = is_file(root .. "/runtime/extension/core/package.json"),
	}
	status.ready = status.repo and status.launcher and status.deps and status.runtime and status.runtime_ts
	status.json = status.json_launcher and status.json_server and status.json_runtime and status.json_core
	return status
end

function M.is_installed()
	return M.status().ready
end

-- JSON support lives in the same checkout; it is optional so a checkout made
-- before json-server.js still serves .uts/.uvue.
function M.json_available()
	return M._opts.json ~= false and M.status().json
end

-- bin/uts-ls and bin/uts-ls-json are Node launchers; Windows needs node to
-- interpret them because it does not honour the shebang.
local function launcher(name)
	local path = M.get_root() .. "/bin/" .. name
	if vim.fn.has("win32") == 1 then
		return { "node", path }
	end
	return { path }
end

function M.cmd()
	return launcher("uts-ls")
end

function M.cmd_json()
	return launcher("uts-ls-json")
end

function M.configure()
	if M._configured then
		return true
	end
	if vim.lsp.config == nil or type(vim.lsp.enable) ~= "function" then
		notify("Neovim 0.11 or newer is required for the uts-ls LSP setup", vim.log.levels.WARN)
		return false
	end

	local capabilities
	local ok, lsp = pcall(require, "uni-app.lsp")
	if ok and type(lsp.get_capabilities) == "function" then
		capabilities = lsp.get_capabilities()
	end

	vim.lsp.config("uts-ls", {
		cmd = M.cmd(),
		filetypes = { "uts", "uvue" },
		root_markers = { "manifest.json", "pages.json", "tsconfig.json" },
		capabilities = capabilities,
	})
	vim.lsp.enable("uts-ls")

	-- The JSON server ships in the same checkout and replaces jsonls for the
	-- project files it understands, so diagnostics are not reported twice.
	if M.json_available() then
		vim.lsp.config("uts-ls-json", {
			cmd = M.cmd_json(),
			filetypes = { "json", "jsonc" },
			root_markers = { "manifest.json", "pages.json", "tsconfig.json" },
			workspace_required = true,
			capabilities = capabilities,
		})
		vim.lsp.enable("uts-ls-json")
		if ok and type(lsp.disable_jsonls) == "function" then
			lsp.disable_jsonls()
		end
	end

	-- Neovim 0.11 does not re-run the enable autocmds for loaded buffers, so a
	-- server installed or enabled mid-session would stay detached.
	if vim.v.vim_did_enter == 1 then
		pcall(vim.cmd.doautoall, "nvim.lsp.enable FileType")
	end

	M._configured = true
	return true
end

-- runtime/ is committed upstream, so extraction is only a repair/refresh path.
-- Accept a local vsix or URL, mirroring scripts/extract.sh.
function M.resolve_runtime_source(explicit)
	if explicit and explicit ~= "" then
		if explicit:match("^https?://") then
			return explicit
		end
		local path = vim.fn.fnamemodify(explicit, ":p")
		return is_file(path) and path or nil
	end

	local root = M.get_root()
	local candidates = {
		vim.fn.fnamemodify(root, ":h") .. "/dcloud-ide.hbuilderx-language-services-latest.vsix",
		root .. "/dcloud-ide.hbuilderx-language-services-latest.vsix",
	}
	for _, candidate in ipairs(candidates) do
		if is_file(candidate) then
			return candidate
		end
	end
end

-- Install in stages: clone or update the checkout, dependencies, runtime. The
-- runtime is vendored upstream; a vsix is only needed to repair it manually.
function M.install(vsix, cb)
	if M._installing then
		notify("uts-ls installation is already running", vim.log.levels.WARN)
		if cb then
			cb(false)
		end
		return
	end

	if not vim.system then
		notify("Neovim 0.11 or newer is required to install uts-ls", vim.log.levels.ERROR)
		if cb then
			cb(false)
		end
		return
	end

	local root = M.get_root()
	M._installing = true
	M._install_failed = false
	M._pull_error = nil

	local function fail(message)
		M._installing = false
		M._install_failed = true
		notify(message, vim.log.levels.ERROR, 10000)
		if cb then
			cb(false)
		end
	end

	local function finish()
		M._installing = false
		local status = M.status(root)
		if not status.ready then
			local missing = {}
			if not status.launcher then
				table.insert(missing, "launcher")
			end
			if not status.deps then
				table.insert(missing, "dependencies")
			end
			if not status.runtime then
				table.insert(missing, "runtime")
			end
			if not status.runtime_ts then
				table.insert(missing, "runtime-ts")
			end
			return fail("uts-ls installation incomplete (missing: " .. table.concat(missing, ", ") .. ")")
		end
		if M._opts.json ~= false and not status.json then
			notify("uts-ls JSON support is missing; update the checkout with :UniUtsLsInstall", vim.log.levels.WARN)
		end
		notify("uts-ls installed: " .. root, vim.log.levels.INFO)
		-- An update can add JSON support to an already configured checkout.
		M._configured = false
		M.configure()
		if not M._pull_error then
			local rev = plugin_revision()
			if rev then
				write_revision(root, rev)
			end
		end
		if cb then
			cb(true)
		end
	end

	local wanted_vsix = vsix or M._opts.vsix

	local steps = {
		function(done)
			if is_dir(root .. "/.git") then
				if not has_cmd("git") then
					return done(true)
				end
				-- An existing checkout can be behind upstream (for example one made
				-- before runtime/ was vendored), so refresh it instead of trusting it.
				notify("Updating uts-ls checkout at " .. root)
				run({ "git", "-C", root, "pull", "--ff-only" }, nil, function(result)
					if result.code ~= 0 then
						-- Local edits or no network: keep the tree and let later
						-- stages report what is actually missing. The revision
						-- stays unmarked so the next start retries the update.
						M._pull_error = output_of(result)
						notify(
							"git pull failed, keeping the existing checkout: " .. output_of(result),
							vim.log.levels.WARN
						)
					end
					done(true)
				end)
				return
			end
			if is_dir(root) and #vim.fn.readdir(root) > 0 then
				return done(false, root .. " exists but is not a uts-ls git checkout")
			end
			if not has_cmd("git") then
				return done(false, "git is required to install uts-ls")
			end
			vim.fn.mkdir(vim.fn.fnamemodify(root, ":h"), "p")
			notify("Cloning uts-ls into " .. root)
			run({ "git", "clone", "--depth=1", M._opts.repo, root }, nil, function(result)
				if result.code ~= 0 then
					return done(false, "git clone failed: " .. output_of(result))
				end
				done(true)
			end)
		end,
		function(done)
			-- A git checkout should already carry the executable bit; a copied
			-- tree may not.
			if vim.fn.has("win32") == 0 and is_file(root .. "/bin/uts-ls") then
				pcall(vim.uv.fs_chmod, root .. "/bin/uts-ls", 493)
			end
			done(true)
		end,
		function(done)
			if is_dir(root .. "/node_modules/typescript-language-server") then
				return done(true)
			end
			local cmd
			if has_cmd("bun") then
				cmd = { "bun", "install" }
			elseif has_cmd("npm") then
				cmd = { "npm", "install", "--no-audit", "--no-fund" }
			else
				return done(false, "Node.js (npm) or Bun is required to install uts-ls dependencies")
			end
			notify("Installing uts-ls dependencies with " .. cmd[1])
			run(cmd, root, function(result)
				if result.code ~= 0 then
					return done(false, cmd[1] .. " install failed: " .. output_of(result))
				end
				done(true)
			end)
		end,
		function(done)
			if is_dir(root .. "/runtime/extension/jsservice/out/tsplugins/node_modules") then
				return done(true)
			end

			-- runtime/ is vendored upstream now, so extraction is only a repair
			-- path for an explicitly supplied vsix. Never call extract.sh bare.
			local wanted = wanted_vsix and wanted_vsix ~= "" and wanted_vsix or nil
			if not wanted then
				return done(
					false,
					"runtime/ is missing from "
						.. root
						.. "; update the checkout or pass a vsix: :UniUtsLsInstall <path-or-url>"
				)
			end
			if not has_cmd("bash") then
				return done(false, "bash is required to run uts-ls/scripts/extract.sh")
			end
			if not has_cmd("unzip") then
				return done(false, "unzip is required to extract the DCloud vsix")
			end

			local source = M.resolve_runtime_source(wanted)
			if not source then
				local shown = wanted:match("^https?://") and wanted or vim.fn.fnamemodify(wanted, ":p")
				return done(false, "vsix not found: " .. shown)
			end

			local function extract(path)
				notify("Extracting DCloud language services from " .. path)
				run({ "bash", root .. "/scripts/extract.sh", path }, root, function(result)
					if result.code ~= 0 then
						return done(false, "extract.sh failed: " .. output_of(result))
					end
					done(true)
				end)
			end

			if source:match("^https?://") then
				download_vsix(source, function(ok, path)
					if not ok then
						return done(false, path)
					end
					extract(path)
				end)
			else
				extract(source)
			end
		end,
	}

	local index = 1
	local function run_next()
		local step = steps[index]
		if not step then
			return finish()
		end
		index = index + 1
		step(function(ok, err)
			if not ok then
				return fail(err or "uts-ls installation failed")
			end
			run_next()
		end)
	end
	run_next()
end

-- Refresh the checkout once after the plugin revision changes. Only called
-- when uts-ls is installed; first-time installs use the FileType path.
function M.maybe_update()
	if not M._opts.auto_update or M._installing then
		return
	end
	local rev = plugin_revision()
	local saved, saved_root = read_revision()
	if not rev or (rev == saved and M.get_root() == saved_root) then
		return
	end
	notify("uni-app.nvim was updated; updating uts-ls")
	M.install(nil, nil)
end

function M.create_commands()
	vim.api.nvim_create_user_command("UniUtsLsInstall", function(opts)
		M.install(opts.args ~= "" and opts.args or nil, nil)
	end, {
		nargs = "?",
		complete = "file",
		desc = "Install, update or repair uts-ls (optional: local vsix path or URL)",
	})
end

function M.setup(opts)
	M._opts = vim.tbl_deep_extend("force", DEFAULTS, opts or {})
	-- Compute directly so a repeated setup() honors a new path or env value.
	M._root = M._opts.path or vim.env.UTS_LS_ROOT or (vim.fn.stdpath("data") .. "/uts-ls")
	M._configured = false
	M._install_failed = false
	M._warned_missing = false
	M._warned_json = false

	if not M._opts.enabled then
		return
	end

	-- uni-app x extensions are meaningful even without the language server.
	require("uni-app.utils").register_filetypes()
	M.create_commands()

	if M.is_installed() then
		local status = M.status()
		M.configure()
		M.maybe_update()
		-- A checkout cloned before json-server.js exists still serves uts/uvue.
		-- Skip this warning while an update is in flight; install() re-checks.
		if not M._installing and M._opts.json ~= false and not status.json and not M._warned_json then
			M._warned_json = true
			notify("uts-ls JSON support is missing; run :UniUtsLsInstall to update the checkout", vim.log.levels.WARN)
		end
		return
	end

	vim.api.nvim_create_autocmd("FileType", {
		pattern = { "uts", "uvue" },
		group = vim.api.nvim_create_augroup("UniAppUtsLs", { clear = true }),
		callback = function()
			if M._installing or M._install_failed then
				return
			end
			if M.is_installed() then
				M.configure()
				return
			end
			if not M._opts.auto_install then
				if not M._warned_missing then
					M._warned_missing = true
					notify("uts-ls is not installed. Run :UniUtsLsInstall [vsix]", vim.log.levels.WARN)
				end
				return
			end
			M.install(nil, nil)
		end,
	})
end

return M
