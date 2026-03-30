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

-- Items definition for registration
M.items = {
	{ name = "file", desc = "File path (relative)", get = M.saved_file },
	{ name = "file_absolute", desc = "File path (absolute)", get = M.saved_file_absolute },
	{ name = "position", desc = "Cursor position (relative)", get = M.saved_position },
	{ name = "position_absolute", desc = "Cursor position (absolute)", get = M.saved_position_absolute },
	{ name = "line", desc = "Line content", get = M.saved_line },
	{ name = "selection", desc = "Visual selection", get = M.saved_selection },
	{ name = "this", desc = "Position if file, else 'this' + selection", get = M.saved_this },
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
}

return M
