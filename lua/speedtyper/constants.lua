local M = {}

-- constants used for positioning and sizing of elements,
-- 0-indexed, because most of the buf/win api's use 0-indexing

---@type integer
M.win_height = 16

---@type integer
M.menu_first_line = 0

---@type integer
M.menu_title_line = 0

---@type integer
M.menu_separator_line = 1

---@type integer
M.menu_game_mode_line = 2

---@type integer
M.menu_text_variant_line = 3

---@type integer
M.menu_length_line = 4

---@type integer
M.menu_separator2_line = 5

---@type integer
M.menu_keymaps_line = 6

---@type integer
M.text_first_line = M.menu_first_line + 8

---@type integer
M.text_num_lines = 3

---@type integer
M.text_middle_line = M.text_first_line + math.floor(M.text_num_lines / 2)

---@type integer
M.stats_line = M.text_first_line + M.text_num_lines + 2

---@type integer
M.info_line = M.text_first_line - 1

-- for calculating different things

---@type integer
M.min_to_sec = 60

---@type integer
M.sec_to_ms = 1000

---@type integer
M.word_length = 5

---@type integer
M.extmark_priority = 50

---@type integer
M.pace_cursor_extmark_priority = 150

return M
