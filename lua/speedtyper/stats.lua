local api = vim.api
local settings = require("speedtyper.settings")
local util = require("speedtyper.util")
local stack = require("speedtyper.stack")
local char_info = require("speedtyper.char_info")
local constants = require("speedtyper.constants")

---@class speedtyper.stats
---@field wpm number
---@field raw_wpm number
---@field wps number
---@field raw_wps number
---@field cps number
---@field cpm number
---@field time number
---@field acc number
---@field length_of_correct_words integer
---@field correct_chars integer number of correctly typed characters
---@field correct_spaces integer number of correctly typed spaces
---@field typed_chars integer number of characters typed
---@field typos integer
---@field text_info speedtyper.stack  stack contains elements of type speedtyper.char_info
local Stats = {}
Stats.__index = Stats

-- NOTE: typos != typed_chars - correct_chars
-- typos is the total number of characters that were typed
-- incorrectly regardless of whether they were corrected or not

---@return speedtyper.stats
function Stats.new()
    local self = setmetatable({
        wpm = 0,
        raw_wpm = 0,
        wps = 0,
        raw_wps = 0,
        cps = 0,
        cpm = 0,
        time = 0,
        acc = 0,
        correct_spaces = 0,
        length_of_correct_words = 0,
        correct_chars = 0,
        typed_chars = 0,
        typos = 0,
        text_info = stack.new(),
    }, Stats)
    return self
end

function Stats:display_stats()
    if not util.speedtyper_is_active() then
        return
    end

    self:set_data()
    self:calculate_wpm()
    self:calculate_raw_wpm()
    self:calculate_wps()
    self:calculate_raw_wps()
    self:calculate_cps()
    self:calculate_cpm()
    self:calculate_acc()

    local win_width = api.nvim_win_get_width(vim.g.speedtyper_winnr)
    local separator = "    "

    -- Stats in priority order; as many as fit on one line are shown so the
    -- display adapts to the window width instead of overflowing.
    local candidates = {
        ("WPM %.2f"):format(self.wpm),
        ("Raw %.2f"):format(self.raw_wpm),
        ("Acc %.1f%%"):format(self.acc),
        ("Time %.1fs"):format(self.time),
        ("CPS %.1f"):format(self.cps),
        ("CPM %.0f"):format(self.cpm),
        ("WPS %.2f"):format(self.wps),
        ("Raw WPS %.2f"):format(self.raw_wps),
    }

    local visible = {}
    local used_width = 0
    for _, part in ipairs(candidates) do
        local added_width = (#visible == 0) and #part or (#separator + #part)
        if #visible == 0 or used_width + added_width <= win_width - 2 then
            table.insert(visible, part)
            used_width = used_width + added_width
        end
    end

    local stats_text = table.concat(visible, separator)
    local text = util.center_text(stats_text, win_width)
    api.nvim_buf_set_lines(
        vim.g.speedtyper_bufnr,
        constants.stats_line,
        constants.stats_line + 1,
        false,
        { text }
    )

    vim.schedule(function()
        util.disable_buffer_modification(vim.g.speedtyper_bufnr)
    end)

    -- Highlight the label (first token) of each visible stat
    local offset = math.floor((win_width - api.nvim_strwidth(stats_text)) / 2)
    for _, part in ipairs(visible) do
        local label_end = part:find(" ") or #part
        api.nvim_buf_add_highlight(
            vim.g.speedtyper_bufnr,
            vim.g.speedtyper_ns_id,
            "speedtyper.hl.main",
            constants.stats_line,
            offset,
            offset + label_end - 1
        )
        offset = offset + #part + #separator
    end
end

function Stats:reset()
    self.wpm = 0
    self.raw_wpm = 0
    self.wps = 0
    self.raw_wps = 0
    self.cps = 0
    self.cpm = 0
    self.time = 0
    self.acc = 0
    self.correct_spaces = 0
    self.length_of_correct_words = 0
    self.correct_chars = 0
    self.typed_chars = 0
    self.typos = 0
    self.text_info:clear()
end

---@param typed string
---@param should_be string
---@param line integer
---@param col integer
function Stats:check_curr_char(typed, should_be, line, col)
    if col == 0 then
        return
    end

    local new_char = char_info.new(typed, should_be, line, col)

    if self.text_info:peek() == new_char then
        return
    end

    self.text_info:push(new_char)
    if typed ~= should_be then
        self.typos = self.typos + 1
        self.mark_typo(line, col)
    else
        self.mark_char(line, col)
    end
end

---@return speedtyper.char_info[]
function Stats:get_typos()
    return vim.tbl_filter(function(char)
        return char:is_typo()
    end, self.text_info:get_table())
end

function Stats:redraw_typos()
    ---@param t speedtyper.char_info
    local chars = vim.tbl_filter(function(t)
        return t.row ~= -1 and t.col ~= -1
    end, self.text_info:get_table())
    for _, info in ipairs(chars) do
        if info:is_typo() then
            self.mark_typo(info.row, info.col)
        else
            self.mark_char(info.row, info.col)
        end
    end
end

---@private
---@param line integer
---@param col integer
function Stats.mark_typo(line, col)
    if line < 0 or vim.g.speedtyper_bufnr == -1 or not settings:get_selected("indicate_typos") then
        return
    end

    api.nvim_buf_add_highlight(
        vim.g.speedtyper_bufnr,
        vim.g.speedtyper_ns_id,
        "speedtyper.hl.error",
        line,
        col - 1,
        col
    )
end

---@private
---@param line integer
---@param col integer
function Stats.mark_char(line, col)
    if line < 0 or vim.g.speedtyper_bufnr == -1 then
        return
    end

    api.nvim_buf_add_highlight(
        vim.g.speedtyper_bufnr,
        vim.g.speedtyper_ns_id,
        "speedtyper.hl.text",
        line,
        col - 1,
        col
    )
end

---@private
-- FIX: checking the last word
function Stats:set_data()
    ---@type speedtyper.char_info[]
    local text_info = self.text_info:get_table()
    self.typed_chars = #text_info
    -- reset accumulators so this function is idempotent (it can be called
    -- more than once per round, e.g. when redisplaying stats)
    self.correct_spaces = 0
    self.length_of_correct_words = 0
    self.correct_chars = 0
    local word_len = 0
    local word_is_correct = true
    for _, info in ipairs(text_info) do
        local char = info.should_be
        local correct = not info:is_typo()
        if char == " " then
            if correct then
                self.correct_spaces = self.correct_spaces + 1
            end
            if word_is_correct then
                self.length_of_correct_words = self.length_of_correct_words + word_len
            end
            word_len = 0
        else
            word_len = word_len + 1
            if not correct then
                word_is_correct = false
            end
        end
    end
    -- check if the last word is correct
    if word_is_correct then
        self.length_of_correct_words = self.length_of_correct_words + word_len
    end
    self.correct_chars = self.length_of_correct_words + self.correct_spaces
end

---@private
function Stats:calculate_wpm()
    if self.time <= 0 then
        self.wpm = 0
        return
    end
    local words = self.correct_chars / constants.word_length
    self.wpm = words / (self.time / constants.min_to_sec)
end

---@private
function Stats:calculate_raw_wpm()
    if self.time <= 0 then
        self.raw_wpm = 0
        return
    end
    local words = self.typed_chars / constants.word_length
    self.raw_wpm = words / (self.time / constants.min_to_sec)
end

---@private
function Stats:calculate_wps()
    if self.time <= 0 then
        self.wps = 0
        return
    end
    local words = self.correct_chars / constants.word_length
    self.wps = words / self.time
end

---@private
function Stats:calculate_raw_wps()
    if self.time <= 0 then
        self.raw_wps = 0
        return
    end
    local words = self.typed_chars / constants.word_length
    self.raw_wps = words / self.time
end

---@private
function Stats:calculate_cps()
    if self.time <= 0 then
        self.cps = 0
        return
    end
    self.cps = self.correct_chars / self.time
end

---@private
function Stats:calculate_cpm()
    if self.time <= 0 then
        self.cpm = 0
        return
    end
    self.cpm = self.cps * constants.min_to_sec
end

---@private
function Stats:calculate_acc()
    if self.correct_chars + self.typos == 0 then
        self.acc = 0
    else
        self.acc = (self.correct_chars / (self.correct_chars + self.typos)) * 100
    end
end

return Stats
