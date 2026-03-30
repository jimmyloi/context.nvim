-- luacheck: globals vim

local config = require("context.config")

local M = {}

-- State storage for saved buffer state
local saved_state = {
	bufnr = nil,
	file = nil,
	file_absolute = nil,
	position = nil,
	position_absolute = nil,
	line = nil,
	selection = nil,
	cursor = nil,
}

local function get_prefix()
	return config.options.path_prefix or ""
end

-- Helper function to get selection range (copied from getters.lua pattern)
local function get_selection_range()
	local mode = vim.fn.mode()
	if mode ~= "v" and mode ~= "V" and mode ~= "\22" then
		return nil
	end

	local start_pos = vim.fn.getpos("v")
	local end_pos = vim.fn.getpos(".")
	local start_row, start_col = start_pos[2], start_pos[3]
	local end_row, end_col = end_pos[2], end_pos[3]

	if start_row > end_row or (start_row == end_row and start_col > end_col) then
		start_row, end_row = end_row, start_row
		start_col, end_col = end_col, start_col
	end

	return {
		mode = mode,
		start_row = start_row,
		start_col = start_col,
		end_row = end_row,
		end_col = end_col,
	}
end

local function format_position(file, range)
	if range then
		if range.start_row == range.end_row then
			return string.format("%s:%d:%d-%d", file, range.start_row, range.start_col, range.end_col)
		else
			return string.format("%s:%d-%d", file, range.start_row, range.end_row)
		end
	end
	if saved_state.cursor then
		return string.format("%s:%d", file, saved_state.cursor[1])
	end
	return file
end

-- Capture current buffer state before switching
function M.capture_state()
	local buf = vim.api.nvim_get_current_buf()
	local file = vim.fn.expand("%:.")
	local file_absolute = vim.fn.expand("%:p")
	local cursor = vim.api.nvim_win_get_cursor(0)
	local selection = get_selection_range()

	saved_state.bufnr = buf
	saved_state.file = file ~= "" and (get_prefix() .. file) or nil
	saved_state.file_absolute = file_absolute ~= "" and file_absolute or nil
	saved_state.cursor = cursor
	saved_state.selection = selection
	saved_state.line = vim.api.nvim_get_current_line()

	-- Format positions
	if file ~= "" then
		saved_state.position = format_position(get_prefix() .. file, selection)
	else
		saved_state.position = nil
	end

	if file_absolute ~= "" then
		saved_state.position_absolute = format_position(file_absolute, selection)
	else
		saved_state.position_absolute = nil
	end
end

-- Getter functions
function M.saved_file()
	return saved_state.file
end

function M.saved_file_absolute()
	return saved_state.file_absolute
end

function M.saved_position()
	return saved_state.position
end

function M.saved_position_absolute()
	return saved_state.position_absolute
end

function M.saved_line()
	return saved_state.line
end

function M.saved_selection()
	if not saved_state.selection then
		return nil
	end

	local range = saved_state.selection
	local buf = saved_state.bufnr
	if not buf or not vim.api.nvim_buf_is_loaded(buf) then
		return nil
	end

	local lines = vim.api.nvim_buf_get_lines(buf, range.start_row - 1, range.end_row, false)
	if #lines == 0 then
		return nil
	end

	if range.mode == "V" then
		return table.concat(lines, "\n")
	elseif range.mode == "\22" then
		for i, line in ipairs(lines) do
			lines[i] = line:sub(range.start_col, range.end_col)
		end
		return table.concat(lines, "\n")
	else
		if #lines == 1 then
			lines[1] = lines[1]:sub(range.start_col, range.end_col)
		else
			lines[1] = lines[1]:sub(range.start_col)
			lines[#lines] = lines[#lines]:sub(1, range.end_col)
		end
		return table.concat(lines, "\n")
	end
end

function M.saved_this()
	local file = M.saved_file()
	if file then
		return M.saved_position()
	end
	local selection = M.saved_selection()
	if selection then
		return "this\n" .. selection
	end
	return "this"
end

local function format_diagnostic(d, bufnr)
	local severity = vim.diagnostic.severity[d.severity] or "UNKNOWN"
	local file = vim.fn.fnamemodify(vim.api.nvim_buf_get_name(bufnr), ":.")
	local end_line = d.end_lnum and d.end_lnum + 1 or d.lnum + 1
	return string.format("[%s] %s @%s:%d-%d", severity, d.message, file, d.lnum + 1, end_line)
end

function M.saved_diagnostics()
	local buf = saved_state.bufnr
	if not buf or not vim.api.nvim_buf_is_loaded(buf) then
		return nil
	end
	local diags = vim.diagnostic.get(buf)
	if #diags == 0 then
		return nil
	end
	local lines = {}
	for _, d in ipairs(diags) do
		table.insert(lines, format_diagnostic(d, buf))
	end
	return table.concat(lines, "\n")
end

function M.saved_diagnostics_all()
	local all_diags = vim.diagnostic.get()
	if #all_diags == 0 then
		return nil
	end

	local diags_by_buf = {}
	for _, d in ipairs(all_diags) do
		local bufnr = d.bufnr
		if not diags_by_buf[bufnr] then
			diags_by_buf[bufnr] = {}
		end
		table.insert(diags_by_buf[bufnr], d)
	end

	local lines = {}
	for bufnr, diags in pairs(diags_by_buf) do
		for _, d in ipairs(diags) do
			table.insert(lines, format_diagnostic(d, bufnr))
		end
	end
	return table.concat(lines, "\n")
end

function M.saved_quickfix()
	local qf = vim.fn.getqflist({ title = 1, items = 1 })
	if not qf.items or #qf.items == 0 then
		return nil
	end

	local lines = {}
	if qf.title and qf.title ~= "" then
		table.insert(lines, "Title: " .. qf.title)
	end
	for _, item in ipairs(qf.items) do
		local bufname = item.bufnr > 0 and vim.api.nvim_buf_get_name(item.bufnr) or ""
		local file = vim.fn.fnamemodify(bufname, ":.")
		local text = item.text or ""
		table.insert(lines, string.format("%s:%d:%d: %s", file, item.lnum, item.col, text))
	end
	return table.concat(lines, "\n")
end

local function get_treesitter_node(node_types)
	local buf = saved_state.bufnr
	if not buf or not vim.api.nvim_buf_is_loaded(buf) then
		return nil
	end

	local parser_ok, parser = pcall(vim.treesitter.get_parser, buf)
	if not parser_ok or not parser then
		return nil
	end

	local tree = parser:parse()[1]
	if not tree then
		return nil
	end

	local root = tree:root()
	local cursor = saved_state.cursor
	if not cursor then
		return nil
	end
	local row, col = cursor[1] - 1, cursor[2]
	local node = root:named_descendant_for_range(row, col, row, col)

	while node do
		local node_type = node:type()
		for _, target_type in ipairs(node_types) do
			if node_type:match(target_type) then
				local start_row, start_col = node:start()
				local file = M.saved_file() or ""

				local name = ""
				for child in node:iter_children() do
					local child_type = child:type()
					if child_type == "identifier" or child_type == "name" or child_type:match("name") then
						name = vim.treesitter.get_node_text(child, buf)
						break
					end
				end

				if name ~= "" then
					return string.format("%s %s %s:%d:%d", node_type, name, file, start_row + 1, start_col + 1)
				else
					return string.format("%s %s:%d:%d", node_type, file, start_row + 1, start_col + 1)
				end
			end
		end
		node = node:parent()
	end
	return nil
end

function M.saved_func()
	return get_treesitter_node({
		"function",
		"method",
		"arrow_function",
		"function_declaration",
		"function_definition",
		"method_definition",
		"function_item",
	})
end

function M.saved_class()
	return get_treesitter_node({
		"class",
		"struct",
		"class_declaration",
		"class_definition",
		"struct_declaration",
		"struct_definition",
		"interface_declaration",
		"interface_definition",
		"enum_declaration",
		"enum_definition",
	})
end

-- Items definition for registration
M.items = {
	{ name = "file", desc = "File path (relative)", get = M.saved_file },
	{ name = "file_absolute", desc = "File path (absolute)", get = M.saved_file_absolute },
	{ name = "position", desc = "Cursor position (relative)", get = M.saved_position },
	{ name = "position_absolute", desc = "Cursor position (absolute)", get = M.saved_position_absolute },
	{ name = "line", desc = "Line content", get = M.saved_line },
	{ name = "selection", desc = "Visual selection", get = M.saved_selection },
	{ name = "this", desc = "Position if file, else 'this' + selection", get = M.saved_this },
	{ name = "diagnostics", desc = "Diagnostics for saved buffer", get = M.saved_diagnostics },
	{ name = "diagnostics_all", desc = "All workspace diagnostics", get = M.saved_diagnostics_all },
	{ name = "quickfix", desc = "Quickfix list with title", get = M.saved_quickfix },
	{ name = "function", desc = "Function at saved cursor (Tree-sitter)", get = M.saved_func },
	{ name = "class", desc = "Class/struct at saved cursor (Tree-sitter)", get = M.saved_class },
}

-- By-name lookup table
M.by_name = {
	saved_file = M.saved_file,
	saved_file_absolute = M.saved_file_absolute,
	saved_position = M.saved_position,
	saved_position_absolute = M.saved_position_absolute,
	saved_line = M.saved_line,
	saved_selection = M.saved_selection,
	saved_this = M.saved_this,
	saved_diagnostics = M.saved_diagnostics,
	saved_diagnostics_all = M.saved_diagnostics_all,
	saved_quickfix = M.saved_quickfix,
	saved_func = M.saved_func,
	saved_class = M.saved_class,
}

return M
