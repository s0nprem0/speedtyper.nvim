-- TODO:
-- - [ ] --   --
-- - [x] override all functions that you don't need
-- - [x] make the input box where the text is always centered and ajust the cursor accordingly
-- - [x] find a way to clear buf text from some line ( see util.clear_buffer_lines )
-- - [ ] progress bar that rises until the mistake is made, when it fills up, you get a life
-- - [ ] use utf-8 functions from speedtyper.util

local api = vim.api
local util = require("speedtyper.util")
local constants = require("speedtyper.constants")
local settings = require("speedtyper.settings")
local sounds = require("speedtyper.sounds")
local logger = require("speedtyper.logger")

---@class speedtyper.pair<T1, T2> { [1]: T1, [2]: T2 }

---@class speedtyper.rain.word_in_sight
---@field word string
---@field pos speedtyper.pair<integer, integer> (line, col)
---@field extm_id integer
---@field typed boolean
---@field match_end integer
local WIS = {}
WIS.__index = WIS

---@param word string
---@param direction? string
function WIS.new(word, direction)
    direction = direction or "down"
    local win_width = api.nvim_win_get_width(vim.g.speedtyper_winnr)
    local win_height = api.nvim_win_get_height(vim.g.speedtyper_winnr)
    local word_width = api.nvim_strwidth(word)

    local start_row, start_col
    if direction == "down" then
        start_row = 0
        start_col = math.random(0, math.max(0, win_width - word_width))
    elseif direction == "up" then
        start_row = win_height - 3
        start_col = math.random(0, math.max(0, win_width - word_width))
    elseif direction == "left" then
        start_row = math.random(0, math.max(0, win_height - 3))
        start_col = win_width - word_width
    elseif direction == "right" then
        start_row = math.random(0, math.max(0, win_height - 3))
        start_col = 0
    else
        start_row = 0
        start_col = math.random(0, math.max(0, win_width - word_width))
    end

    local self = setmetatable({
        word = word,
        pos = { start_row, start_col },
        extm_id = -1,
        typed = false,
        match_end = 0,
    }, WIS)
    return self
end

---@param typed string
---@return boolean
function WIS:check(typed)
    if self.typed then
        return false
    end
    if #typed > #self.word then
        self.match_end = 0
        return false
    end
    if typed == self.word then
        self.typed = true
        self:del_extmark()
        return true
    end
    self.match_end = (self.word:sub(1, #typed) == typed) and #typed or 0
    return false
end

function WIS:set_extmark()
    self.extm_id =
        api.nvim_buf_set_extmark(vim.g.speedtyper_bufnr, vim.g.speedtyper_ns_id, self.pos[1], 0, {
            virt_text = { { self.word, "speedtyper.hl.sub" } },
            virt_text_win_col = self.pos[2],
            priority = constants.extmark_priority,
        })
end

function WIS:update_extmark()
    if self.extm_id == -1 then
        return
    end

    self.extm_id =
        api.nvim_buf_set_extmark(vim.g.speedtyper_bufnr, vim.g.speedtyper_ns_id, self.pos[1], 0, {
            virt_text = {
                { self.word:sub(1, self.match_end), "speedtyper.hl.text" },
                { self.word:sub(self.match_end + 1), "speedtyper.hl.sub" },
            },
            virt_text_win_col = self.pos[2],
            priority = constants.extmark_priority,
            id = self.extm_id,
        })
end

function WIS:del_extmark()
    if self.extm_id == -1 then
        return
    end
    api.nvim_buf_del_extmark(vim.g.speedtyper_bufnr, vim.g.speedtyper_ns_id, self.extm_id)
    self.extm_id = -1
end

---@class speedtyper.game_mode.rain : speedtyper.game_mode
---@field private lives integer
---@field private lives_extm_id integer
---@field private typed_word string
---@field private words_in_sight speedtyper.rain.word_in_sight[]
---@field private input_box_border_extm_ids integer[]
---@field private wpm integer
---@field private wpm_increase_interval integer
---@field private rain_direction string
---@field private rain_starting_speed integer
---@field private rain_speed_increase integer
local Rain = require("speedtyper.game_modes._game_mode"):new({
    typed_word = "",
    lives_extm_id = nil,
    words_in_sight = {},
    input_box_border_extm_ids = {},
})
Rain.__index = Rain

---@private
function Rain:stop()
    self.enable_completion()
    self.restore_window_size()
    if self.timer then
        self.timer:stop()
        self.timer:close()
        self.timer = nil
    end
    pcall(util.unset_keymaps, settings.general.keymaps.start_game, vim.g.speedtyper_bufnr)

    logger:log("game mode stopped")
end

---@private
function Rain:init()
    self:reset_values()

    self.resize_window()

    self:set_keymaps()

    self:draw_input_box()

    vim.keymap.set("i", "<space>", "<nop>", { buffer = vim.g.speedtyper_bufnr })

    logger:log("rain game mode started")
end

---@private
function Rain:reset_values()
    self.lives = settings:get_selected("rain_lives")
    self.word_count = 0
    self.typed_word = ""
    self.words_in_sight = {}
    self.timer = nil
    self.ignore_next_change = true
    self.text_generator:reset()
    self.text_generator:update_lang()
    self.wpm_increase_interval = settings:get_selected("rain_wpm_increase_interval")
    self.rain_direction = settings:get_selected("rain_direction") or "down"
    self.rain_starting_speed = settings:get_selected("rain_starting_speed") or 30
    self.rain_speed_increase = settings:get_selected("rain_speed_increase") or 1
    self.current_speed = self.rain_starting_speed
    self.elapsed_time = 0
    self.stats:reset()
end

---@private
function Rain:set_extmarks() end

---@private
---@param add_new boolean
function Rain:update_extmarks(add_new)
    if add_new then
        local win_width = api.nvim_win_get_width(vim.g.speedtyper_winnr)
        local win_height = api.nvim_win_get_height(vim.g.speedtyper_winnr)
        local direction = self.rain_direction or "down"

        for i = #self.words_in_sight, 1, -1 do
            local wis = self.words_in_sight[i]
            wis:update_extmark()

            if direction == "down" then
                wis.pos[1] = wis.pos[1] + 1
                -- Check if word went past bottom
                if wis.pos[1] >= win_height - 2 then
                    if not wis.typed then
                        self.lives = self.lives - 1
                    end
                    wis:del_extmark()
                    table.remove(self.words_in_sight, i)
                end
            elseif direction == "up" then
                wis.pos[1] = wis.pos[1] - 1
                -- Check if word went past top
                if wis.pos[1] < 0 then
                    if not wis.typed then
                        self.lives = self.lives - 1
                    end
                    wis:del_extmark()
                    table.remove(self.words_in_sight, i)
                end
            elseif direction == "left" then
                wis.pos[2] = wis.pos[2] - 1
                -- Check if word went past left edge
                local word_width = api.nvim_strwidth(wis.word)
                if wis.pos[2] <= -word_width then
                    if not wis.typed then
                        self.lives = self.lives - 1
                    end
                    wis:del_extmark()
                    table.remove(self.words_in_sight, i)
                end
            elseif direction == "right" then
                wis.pos[2] = wis.pos[2] + 1
                -- Check if word went past right edge
                if wis.pos[2] >= win_width then
                    if not wis.typed then
                        self.lives = self.lives - 1
                    end
                    wis:del_extmark()
                    table.remove(self.words_in_sight, i)
                end
            end
        end
    else
        for _, wis in ipairs(self.words_in_sight) do
            wis:update_extmark()
        end
    end
end

---@private
---@param args on_bytes_args
function Rain:handle_typing(args)
    -- NOTE: row, col, prev_row, prev_col are zero-indexed positions in the vim's grid (or whatever it's called)
    -- so we'll be adding 1 to them to make them one-indexed because some of the functions we use require one-indexed values

    -- center_box_text also updates self.typed_word from the input box
    self:center_box_text()

    -- Check whether the typed word matches any word currently in sight
    local completed_idx = nil
    for i, wis in ipairs(self.words_in_sight) do
        if wis:check(self.typed_word) then
            completed_idx = i
            break
        end
    end

    if completed_idx then
        local wis = table.remove(self.words_in_sight, completed_idx)
        self.word_count = self.word_count + 1

        -- count the completed word and its trailing space as correctly typed
        -- (row = -1 means "do not draw highlights", since rain has no text area)
        for j = 1, #wis.word do
            local ch = wis.word:sub(j, j)
            self.stats:check_curr_char(ch, ch, -1, j)
        end
        self.stats:check_curr_char(" ", " ", -1, #wis.word + 1)

        self.typed_word = ""
        self.clear_box_text()
    end

    self:update_extmarks(false)
end

---@private
function Rain:live_progress_text()
    local direction = self.rain_direction or "down"
    return string.format("Lives: %d | Time: %.1fs | Speed: %d wpm (+%d/sec) | Dir: %s",
        self.lives, self.elapsed_time, self.current_speed, self.rain_speed_increase, direction)
end

---@private
---@param text string
function Rain:update_info_line(text)
    if not util.speedtyper_is_active() then
        return
    end

    self.info_extm_id = api.nvim_buf_set_extmark(
        vim.g.speedtyper_bufnr,
        vim.g.speedtyper_ns_id,
        constants.info_line,
        0,
        {
            virt_text = {
                {
                    text,
                    "speedtyper.hl.main",
                },
            },
            id = self.info_extm_id,
            priority = constants.extmark_priority,
        }
    )
end

---@private
function Rain:start_game()
    local speedtyper_win_config = api.nvim_win_get_config(vim.g.speedtyper_winnr)
    local box_width = math.floor(speedtyper_win_config.width / 2)
    local box_left_border = box_width - math.floor(box_width / 2)
    util.set_cursor_pos(speedtyper_win_config.height, box_left_border + math.floor(box_width / 2))
    self:attach_to_speedtyper_buffer()
    api.nvim_set_option_value("modifiable", true, { buf = vim.g.speedtyper_bufnr })
    vim.cmd.startinsert()
    self.disable_completion()
    self:start_timer()
    util.clear_buffer_lines(
        vim.g.speedtyper_bufnr,
        0,
        api.nvim_win_get_config(vim.g.speedtyper_winnr).height - 2
    )
end

---@private
function Rain:new_game() end

---@private
function Rain:restart() end

---@private
function Rain:start_timer()
    if not self.timer then
        self.timer = vim.uv.new_timer()
    end
    self.current_speed = self.rain_starting_speed
    local time_until_speed_increase = self.wpm_increase_interval
    self.time_sec = constants.min_to_sec / self.current_speed
    self.elapsed_time = 0
    self.timer:start(
        0,
        100,
        vim.schedule_wrap(function()
            if not util.speedtyper_is_active() or self.lives <= 0 then
                self:stop()
                self:game_over()
                return
            end

            self.time_sec = self.time_sec + 0.1
            self.elapsed_time = self.elapsed_time + 0.1
            time_until_speed_increase = time_until_speed_increase - 0.1

            if time_until_speed_increase < 0 then
                time_until_speed_increase = self.wpm_increase_interval
                self.current_speed = self.current_speed + self.rain_speed_increase
            end

            if self.time_sec > constants.min_to_sec / self.current_speed then
                self:update_info_line(self:live_progress_text())

                self:add_new_word()

                self:update_extmarks(true)

                self.time_sec = self.time_sec - constants.min_to_sec / self.current_speed
            end
        end)
    )
end

---@private
function Rain:game_over()
    -- Clear all words
    for _, wis in ipairs(self.words_in_sight) do
        wis:del_extmark()
    end
    self.words_in_sight = {}

    -- Remove the input box borders so they don't overlap the final stats
    self:clear_input_box()

    -- Display final stats
    util.clear_buffer_lines(vim.g.speedtyper_bufnr, 0, constants.win_height)
    self.stats.time = self.elapsed_time
    self.stats:display_stats()

    -- Show game over message
    local game_over_text = util.center_text(
        "Game Over! Lives: 0",
        api.nvim_win_get_width(vim.g.speedtyper_winnr)
    )
    api.nvim_buf_set_lines(
        vim.g.speedtyper_bufnr,
        constants.text_middle_line,
        constants.text_middle_line + 1,
        false,
        { game_over_text }
    )
end

---@private
function Rain.resize_window()
    local speedtyper_win_config = api.nvim_win_get_config(vim.g.speedtyper_winnr)
    -- TODO: make constant for .9
    local new_height = math.floor(0.9 * (vim.o.lines - vim.o.cmdheight))
    speedtyper_win_config.height = new_height
    api.nvim_win_set_config(vim.g.speedtyper_winnr, speedtyper_win_config)
    util.clear_buffer_lines(vim.g.speedtyper_bufnr, 1, new_height)

    logger:log("rain mode changed window height to " .. speedtyper_win_config.height)
end

---@private
function Rain.restore_window_size()
    if not util.speedtyper_is_active() then
        return
    end

    local speedtyper_win_config = api.nvim_win_get_config(vim.g.speedtyper_winnr)
    speedtyper_win_config.height = constants.win_height
    api.nvim_win_set_config(vim.g.speedtyper_winnr, speedtyper_win_config)

    logger:log("rain mode restored window height")
end

---@private
---remove the border extmarks of the input box (e.g. before redrawing or on game over)
function Rain:clear_input_box()
    for _, extm_id in ipairs(self.input_box_border_extm_ids) do
        pcall(
            api.nvim_buf_del_extmark,
            vim.g.speedtyper_bufnr,
            vim.g.speedtyper_ns_id,
            extm_id
        )
    end
    self.input_box_border_extm_ids = {}
end

---@private
function Rain:draw_input_box()
    -- "╔", "═", "╗", "║", "╝", "═", "╚", "║"
    self:clear_input_box()
    local speedtyper_win_config = api.nvim_win_get_config(vim.g.speedtyper_winnr)
    local box_width = math.floor(speedtyper_win_config.width / 2)
    local box_left_border = box_width - math.floor(box_width / 2)

    api.nvim_buf_set_text(
        vim.g.speedtyper_bufnr,
        speedtyper_win_config.height - 1,
        0,
        speedtyper_win_config.height - 1,
        0,
        { (" "):rep(speedtyper_win_config.width - 1) }
    )

    table.insert(
        self.input_box_border_extm_ids,
        api.nvim_buf_set_extmark(
            vim.g.speedtyper_bufnr,
            vim.g.speedtyper_ns_id,
            speedtyper_win_config.height - 1,
            0,
            {
                virt_text = { { "║", "speedtyper.hl.main" } },
                virt_text_win_col = box_left_border,
                priority = constants.extmark_priority,
            }
        )
    )

    table.insert(
        self.input_box_border_extm_ids,
        api.nvim_buf_set_extmark(
            vim.g.speedtyper_bufnr,
            vim.g.speedtyper_ns_id,
            speedtyper_win_config.height - 2,
            0,
            {
                virt_text = {
                    { "╔", "speedtyper.hl.main" },
                    { ("═"):rep(box_width - 2), "speedtyper.hl.main" },
                    { "╗", "speedtyper.hl.main" },
                },
                virt_text_win_col = box_left_border,
                priority = constants.extmark_priority,
            }
        )
    )

    table.insert(
        self.input_box_border_extm_ids,
        api.nvim_buf_set_extmark(
            vim.g.speedtyper_bufnr,
            vim.g.speedtyper_ns_id,
            speedtyper_win_config.height - 1,
            0,
            {
                virt_text = { { "║", "speedtyper.hl.main" } },
                virt_text_win_col = box_left_border + box_width - 1,
                priority = constants.extmark_priority,
            }
        )
    )
end

---@private
function Rain:center_box_text()
    local box_line = api.nvim_buf_get_lines(vim.g.speedtyper_bufnr, -2, -1, false)[1]
    local box_text_start, box_text_end = box_line:find("%S+")

    if box_text_start == nil then
        self.typed_word = ""
        return
    end

    local box_text = box_line:sub(box_text_start, box_text_end)
    self.typed_word = box_text

    local win_width = api.nvim_win_get_width(vim.g.speedtyper_winnr)
    local new_text = (" "):rep(math.floor((win_width - #box_text) / 2))
        .. box_text
        .. (" "):rep(math.floor((win_width - #box_text) / 2))

    self.ignore_next_change = true
    api.nvim_buf_set_text(vim.g.speedtyper_bufnr, -1, 0, -1, -1, { new_text })

    util.set_cursor_pos(
        api.nvim_win_get_height(vim.g.speedtyper_winnr),
        math.floor((win_width - #box_text) / 2) + #box_text
    )
end

---@private
function Rain.clear_box_text()
    local win_width = api.nvim_win_get_width(vim.g.speedtyper_winnr)
    api.nvim_buf_set_text(vim.g.speedtyper_bufnr, -1, 0, -1, -1, { (" "):rep(win_width) })
    util.set_cursor_pos(api.nvim_win_get_height(vim.g.speedtyper_winnr), math.floor(win_width / 2))
end

---@private
function Rain:add_new_word()
    local max_words = (self.rain_direction == "left" or self.rain_direction == "right")
        and (api.nvim_win_get_width(vim.g.speedtyper_winnr) - 2)
        or (api.nvim_win_get_height(vim.g.speedtyper_winnr) - 2)

    if #self.words_in_sight >= max_words then
        -- remove last word
        ---@type speedtyper.rain.word_in_sight
        local wis = table.remove(self.words_in_sight, #self.words_in_sight)
        if not wis.typed then
            self.lives = self.lives - 1
        end
        wis:del_extmark()
    end
    local new_word = self.text_generator:get_word()
    local words = vim.iter(self.words_in_sight)
        :map(function(wis)
            return wis.word
        end)
        :totable()
    while util.tbl_contains(words, new_word) do
        new_word = self.text_generator:get_word()
        words = vim.iter(self.words_in_sight)
            :map(function(wis)
                return wis.word
            end)
            :totable()
    end
    local new_wis = WIS.new(new_word, self.rain_direction)
    new_wis:set_extmark()
    table.insert(self.words_in_sight, 1, new_wis)
end

return Rain:new()
