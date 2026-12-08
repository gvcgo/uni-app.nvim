local M = {}

local function fail(message)
	vim.notify("UniPage: " .. message, vim.log.levels.ERROR)
end

local function read_file(path)
	local file, err = io.open(path, "rb")
	if not file then
		return nil, err
	end
	local content = file:read("*a")
	file:close()
	return content
end

local function parse_jsonc(content)
	local tokens, parts = {}, {}
	local i = 1
	while i <= #content do
		local char = content:sub(i, i)
		local start = i
		if char == '"' then
			i = i + 1
			while i <= #content do
				local c = content:sub(i, i)
				if c == "\\" then
					i = i + 2
				elseif c == '"' then
					i = i + 1
					break
				else
					i = i + 1
				end
			end
			local value = content:sub(start, i - 1)
			tokens[#tokens + 1] = { value = value, pos = start, finish = i - 1 }
			parts[#parts + 1] = value
		elseif content:sub(i, i + 1) == "//" then
			i = content:find("\n", i + 2, true) or (#content + 1)
			parts[#parts + 1] = content:sub(start, i - 1):gsub("[^\r\n]", " ")
		elseif content:sub(i, i + 1) == "/*" then
			local closing = content:find("*/", i + 2, true)
			if not closing then
				return nil, nil, "Unterminated comment"
			end
			i = closing + 2
			parts[#parts + 1] = content:sub(start, i - 1):gsub("[^\r\n]", " ")
		elseif char:match("%s") then
			parts[#parts + 1] = char
			i = i + 1
		elseif char:match('[%{%}%[%]:,]') then
			tokens[#tokens + 1] = { value = char, pos = i, finish = i }
			parts[#parts + 1] = char
			i = i + 1
		else
			i = i + 1
			while i <= #content and not content:sub(i, i):match('[%s%{%}%[%]:,"]') do
				i = i + 1
			end
			local value = content:sub(start, i - 1)
			tokens[#tokens + 1] = { value = value, pos = start, finish = i - 1 }
			parts[#parts + 1] = value
		end
	end
	local clean = table.concat(parts)
	for index = #tokens - 1, 1, -1 do
		local token, next_token = tokens[index], tokens[index + 1]
		if token.value == "," and (next_token.value == "]" or next_token.value == "}") then
			clean = clean:sub(1, token.pos - 1) .. " " .. clean:sub(token.pos + 1)
		end
	end
	local ok, decoded = pcall(vim.json.decode, clean)
	if not ok or type(decoded) ~= "table" then
		return nil, nil, "Invalid JSONC"
	end
	return decoded, tokens
end

local function register(content, path)
	local data, tokens, err = parse_jsonc(content)
	if not data then
		return nil, err
	end
	if type(data.pages) ~= "table" or not vim.islist(data.pages) then
		return nil, 'pages.json must contain a "pages" array'
	end
	for _, page in ipairs(data.pages) do
		if type(page) == "table" and page.path == path then
			return content
		end
	end

	local depth, opening, closing = 0, nil, nil
	for index, token in ipairs(tokens) do
		if token.value == "{" or token.value == "[" then
			depth = depth + 1
		elseif token.value == "}" or token.value == "]" then
			depth = depth - 1
		end
		if depth == 1 and token.value:sub(1, 1) == '"' and tokens[index + 1] and tokens[index + 1].value == ":" then
			local ok, key = pcall(vim.json.decode, token.value)
			if ok and key == "pages" and tokens[index + 2] and tokens[index + 2].value == "[" then
				opening = index + 2
			end
		end
		if opening and index > opening and depth == 1 and token.value == "]" then
			closing = index
			break
		end
	end
	if not opening or not closing then
		return nil, 'Cannot locate the "pages" array'
	end

	local last = tokens[closing - 1]
	local separator = closing > opening + 1 and last.value ~= "," and "," or ""
	local before = content:sub(1, last.finish) .. separator .. content:sub(last.finish + 1, tokens[closing].pos - 1)
	local newline = content:find("\r\n", 1, true) and "\r\n" or "\n"
	local line = content:sub(1, tokens[opening].pos):match("([^\n]*)$") or ""
	local indent = line:match("^([ \t]*)") or ""
	local unit = content:match("\n([ \t]+)\"") or "  "
	local entry = newline .. indent .. unit .. '{ "path": ' .. vim.json.encode(path) .. " }" .. newline .. indent
	return before .. entry .. content:sub(tokens[closing].pos)
end

function M.create(name)
	if name == "" or name == "." or name == ".." or name:find("[/\\%c]") then
		return fail("Invalid page name")
	end
	local pages_file = require("uni-app.utils").get_pages_json_path()
	if not pages_file then
		return fail("pages.json not found")
	end
	local buffer = vim.fn.bufnr(pages_file)
	if buffer ~= -1 and vim.api.nvim_buf_is_loaded(buffer) and vim.bo[buffer].modified then
		return fail("Save pages.json before creating a page")
	end
	local dir = vim.fs.dirname(pages_file)
	local manifest, manifest_err = read_file(dir .. "/manifest.json")
	if not manifest then
		return fail("Cannot read manifest.json: " .. tostring(manifest_err))
	end
	local project, _, parse_err = parse_jsonc(manifest)
	if not project then
		return fail("Cannot parse manifest.json: " .. parse_err)
	end
	local is_x = project["uni-app-x"] ~= nil
	local file = dir .. "/pages/" .. name .. "/" .. name .. (is_x and ".uvue" or ".vue")
	local pages, read_err = read_file(pages_file)
	if not pages then
		return fail("Cannot read pages.json: " .. tostring(read_err))
	end
	local updated, register_err = register(pages, "pages/" .. name .. "/" .. name)
	if not updated then
		return fail(register_err)
	end
	local made = vim.fn.mkdir(vim.fs.dirname(file), "p")
	if made == 0 and vim.fn.isdirectory(vim.fs.dirname(file)) ~= 1 then
		return fail("Cannot create page directory")
	end
	local fd, open_err = vim.uv.fs_open(file, "wx", 420)
	if not fd then
		return fail("Cannot create page (it may already exist): " .. tostring(open_err))
	end
	local contents = '<template>\n\t<view>\n\t\t<text>Page</text>\n\t</view>\n</template>\n'
	local written, write_err = vim.uv.fs_write(fd, contents, 0)
	vim.uv.fs_close(fd)
	if not written or written ~= #contents then
		vim.uv.fs_unlink(file)
		return fail("Cannot write page: " .. tostring(write_err))
	end
	if updated ~= pages then
		local tempdir, temp_err = vim.uv.fs_mkdtemp(pages_file .. ".uni-page-XXXXXX")
		if not tempdir then
			vim.uv.fs_unlink(file)
			return fail("Cannot create temporary directory: " .. tostring(temp_err))
		end
		local temp = tempdir .. "/pages.json"
		local stat = vim.uv.fs_stat(pages_file)
		local tempfd, open_error = vim.uv.fs_open(temp, "wx", stat and stat.mode or 420)
		if not tempfd then
			vim.uv.fs_rmdir(tempdir)
			vim.uv.fs_unlink(file)
			return fail("Cannot create temporary pages.json: " .. tostring(open_error))
		end
		local ok, update_err = vim.uv.fs_write(tempfd, updated, 0)
		local closed, close_err = vim.uv.fs_close(tempfd)
		if not ok or ok ~= #updated or not closed then
			vim.uv.fs_unlink(temp)
			vim.uv.fs_rmdir(tempdir)
			vim.uv.fs_unlink(file)
			return fail("Cannot update pages.json: " .. tostring(update_err or close_err))
		end
		local renamed, rename_err = vim.uv.fs_rename(temp, pages_file)
		if not renamed then
			vim.uv.fs_unlink(temp)
			vim.uv.fs_rmdir(tempdir)
			vim.uv.fs_unlink(file)
			return fail("Cannot replace pages.json: " .. tostring(rename_err))
		end
		vim.uv.fs_rmdir(tempdir)
		if buffer ~= -1 and vim.api.nvim_buf_is_loaded(buffer) then
			vim.api.nvim_buf_call(buffer, function()
				vim.cmd("silent edit!")
			end)
		end
	end
	vim.cmd("hide edit " .. vim.fn.fnameescape(file))
	vim.notify("Page created and registered: " .. file, vim.log.levels.INFO)
end

return M
