-- luacheck: globals vim

local config = require("context.config")

local M = {}

-- State storage for previous buffer
local prev_state = {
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
	if prev_state.cursor then
		return string.format("%s:%d", file, prev_state.cursor[1])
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

	prev_state.bufnr = buf
	prev_state.file = file ~= "" and (get_prefix() .. file) or nil
	prev_state.file_absolute = file_absolute ~= "" and file_absolute or nil
	prev_state.cursor = cursor
	prev_state.selection = selection
	prev_state.line = vim.api.nvim_get_current_line()

	-- Format positions
	if file ~= "" then
		prev_state.position = format_position(get_prefix() .. file, selection)
	else
		prev_state.position = nil
	end

	if file_absolute ~= "" then
		prev_state.position_absolute = format_position(file_absolute, selection)
	else
		prev_state.position_absolute = nil
	end
end

-- Getter functions
function M.prev_file()
	return prev_state.file
end

function M.prev_file_absolute()
	return prev_state.file_absolute
end

function M.prev_position()
	return prev_state.position
end

function M.prev_position_absolute()
	return prev_state.position_absolute
end

function M.prev_line()
	return prev_state.line
end

function M.prev_selection()
	if not prev_state.selection then
		return nil
	end

	local range = prev_state.selection
	local buf = prev_state.bufnr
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

function M.prev_this()
	local file = M.prev_file()
	if file then
		return M.prev_position()
	end
	local selection = M.prev_selection()
	if selection then
		return "this\n" .. selection
	end
	return "this"
end

-- Items definition for registration
M.items = {
	{ name = "prev_file", desc = "Prev file path (relative)", get = M.prev_file },
	{ name = "prev_file_absolute", desc = "Prev file path (absolute)", get = M.prev_file_absolute },
	{ name = "prev_position", desc = "Cursor position (relative) of the prev buffer", get = M.prev_position },
	{ name = "prev_position_absolute", desc = "Cursor position (absolute) of the prev buffer", get = M.prev_position_absolute },
	{ name = "prev_line", desc = "Line content of the prev buffer", get = M.prev_line },
	{ name = "prev_selection", desc = "Visual selection of the prev buffer", get = M.prev_selection },
	{ name = "prev_this", desc = "Position if prev file, else 'this' + selection", get = M.prev_this },
}

-- By-name lookup table
M.by_name = {
	prev_file = M.prev_file,
	prev_file_absolute = M.prev_file_absolute,
	prev_position = M.prev_position,
	prev_position_absolute = M.prev_position_absolute,
	prev_line = M.prev_line,
	prev_selection = M.prev_selection,
	prev_this = M.prev_this,
}

return M
