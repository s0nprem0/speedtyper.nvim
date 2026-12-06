local api = vim.api
local util = require("speedtyper.util")
local constants = require("speedtyper.constants")
local settings = require("speedtyper.settings")

---@class speedtyper.menu
---@field round speedtyper.round
---@field game_mode_buttons string[]
---@field text_variant_buttons string[]
---@field length_buttons string[]
local Menu = {}
Menu.__index = Menu

---@return speedtyper.menu
function Menu.new()
    local self = setmetatable({
        round = require("speedtyper.round"),
        -- Game mode buttons
        game_mode_buttons = { "time", "words", "rain", "custom" },
        -- Text variant buttons
        text_variant_buttons = { "punctuation", "numbers" },
        -- Length buttons
        length_buttons = { "15", "30", "60", "120" },
    }, Menu)
    return self
end

---@private
---@return string
function Menu:build_game_mode_line()
    local parts = { "  Game Mode: " }
    for _, btn in ipairs(self.game_mode_buttons) do
        table.insert(parts, (" %s "):format(btn))
    end
    return table.concat(parts)
end

---@private
---@return string
function Menu:build_text_variant_line()
    local parts = { "  Text:      " }
    for _, btn in ipairs(self.text_variant_buttons) do
        local label = btn:sub(1, 1):upper() .. btn:sub(2)
        table.insert(parts, (" %s "):format(label))
    end
    return table.concat(parts)
end

---@private
---@return string
function Menu:build_length_line()
    local parts = { "  Length:    " }
    for _, btn in ipairs(self.length_buttons) do
        table.insert(parts, (" %ss "):format(btn))
    end
    return table.concat(parts)
end

---@private
---@return string
function Menu:build_keymaps_line()
    local function keymap_str(key)
        return type(key) == "table" and table.concat(key, "/") or key
    end

    return ("  Keys:  Start: %s   New: %s   Restart: %s   Hover: %s   Select: %s"):format(
        keymap_str(settings.general.keymaps.start_game),
        keymap_str(settings.general.keymaps.new_game),
        keymap_str(settings.general.keymaps.restart_game),
        keymap_str(settings.general.keymaps.hover),
        keymap_str(settings.general.keymaps.press_button)
    )
end

---@private
function Menu:update_button_lines()
    local bufnr = vim.g.speedtyper_bufnr
    local win_width = api.nvim_win_get_width(vim.g.speedtyper_winnr)

    -- Clear all menu lines
    util.clear_buffer_lines(bufnr, constants.menu_first_line, constants.text_first_line)

    local function set_line(line, text)
        api.nvim_buf_set_lines(bufnr, line, line + 1, false, { text })
    end

    -- Title line
    set_line(constants.menu_title_line, util.center_text("  ⌨  SpeedTyper  ", win_width))

    -- Separator lines
    local sep = " " .. ("─"):rep(win_width - 2)
    set_line(constants.menu_separator_line, sep)
    set_line(constants.menu_separator2_line, sep)

    -- Option lines
    set_line(constants.menu_game_mode_line, self:build_game_mode_line())
    set_line(constants.menu_text_variant_line, self:build_text_variant_line())
    set_line(constants.menu_length_line, self:build_length_line())

    -- Keymaps line
    set_line(constants.menu_keymaps_line, self:build_keymaps_line())

    -- Highlight all buttons
    self:highlight_buttons()
end

function Menu:display_menu()
    self:update_button_lines()
    self:set_keymaps()
    self.round:start_round()
end

function Menu:exit_menu()
    if self.round then
        self.round:end_round()
    end
end

---@return integer
function Menu:get_width()
    -- natural width derived from the widest menu line (called before the window exists)
    local max = 0
    local lines = {
        self:build_game_mode_line(),
        self:build_text_variant_line(),
        self:build_length_line(),
        self:build_keymaps_line(),
    }
    for _, line in ipairs(lines) do
        max = math.max(max, api.nvim_strwidth(line))
    end
    -- +2 keeps the separator (win_width - 2) and border inside the window
    return math.max(max + 2, 60)
end

---@private
---@param button string
function Menu:activate_button(button)
    -- Find out in which group the button belongs
    local should_restart = false
    if settings.round.text_variant[button] ~= nil then
        -- Both can be active at the same time (toggle)
        settings.round.text_variant[button] = not settings.round.text_variant[button]
    elseif settings.round.game_mode[button] ~= nil then
        -- One needs to be active at all times (radio)
        for b, _ in pairs(settings.round.game_mode) do
            settings.round.game_mode[b] = false
        end
        settings.round.game_mode[button] = true
        should_restart = true
    elseif settings.round.length[button] ~= nil then
        -- One needs to be active at all times (radio)
        for b, _ in pairs(settings.round.length) do
            settings.round.length[b] = false
        end
        settings.round.length[button] = true
        should_restart = true
    end
    self:update_button_lines()

    if should_restart then
        self.round:end_round()
        self.round:start_round()
    end
end

---@private
function Menu:set_keymaps()
    local function get_cword()
        local button = vim.fn.expand("<cword>")
        button = util.trim(button)
        -- Filter out non-button words
        local valid_buttons = {}
        vim.list_extend(valid_buttons, self.game_mode_buttons)
        vim.list_extend(valid_buttons, self.text_variant_buttons)
        vim.list_extend(valid_buttons, self.length_buttons)
        -- Text variant buttons are displayed capitalized but stored lowercase
        -- Length buttons are displayed with 's' suffix (e.g., "15s") but stored without
        local button_lower = button:lower()
        local normalized_button = button_lower:gsub("s$", "") -- strip trailing 's' for length buttons
        if vim.tbl_contains(valid_buttons, normalized_button) then
            self:activate_button(normalized_button)
        elseif vim.tbl_contains(valid_buttons, button_lower) then
            self:activate_button(button_lower)
        end
    end
    util.set_keymaps(
        settings.general.keymaps.press_button,
        get_cword,
        { buffer = vim.g.speedtyper_bufnr, desc = "speedtyper: press button" }
    )
end

---@private
function Menu:highlight_buttons()
    local ns_id = vim.g.speedtyper_ns_id
    local bufnr = vim.g.speedtyper_bufnr

    -- Clear highlights for all option lines
    for line = constants.menu_game_mode_line, constants.menu_keymaps_line do
        api.nvim_buf_clear_namespace(bufnr, ns_id, line, line + 1)
    end

    -- Highlight buttons on a specific line
    ---@param line_num integer
    ---@param buttons string[]
    ---@param settings_table table<string, boolean>
    ---@param label_fn fun(button: string): string
    local function highlight_line_buttons(line_num, buttons, settings_table, label_fn)
        local line_text = api.nvim_buf_get_lines(bufnr, line_num, line_num + 1, false)[1] or ""
        for _, btn in ipairs(buttons) do
            local label = label_fn(btn)
            local pattern = " " .. label .. " "
            local button_begin, button_end = string.find(line_text, pattern, 1, true)
            if button_begin and button_end then
                -- convert to 0-indexed, end-exclusive columns
                button_begin = button_begin - 1
                button_end = button_end - 1
                local hl_group = settings_table[btn] and "speedtyper.hl.main" or "speedtyper.hl.sub"
                api.nvim_buf_add_highlight(bufnr, ns_id, hl_group, line_num, button_begin, button_end)
            end
        end
    end

    highlight_line_buttons(
        constants.menu_game_mode_line,
        self.game_mode_buttons,
        settings.round.game_mode,
        function(btn)
            return btn
        end
    )
    highlight_line_buttons(
        constants.menu_text_variant_line,
        self.text_variant_buttons,
        settings.round.text_variant,
        function(btn)
            return btn:sub(1, 1):upper() .. btn:sub(2)
        end
    )
    highlight_line_buttons(
        constants.menu_length_line,
        self.length_buttons,
        settings.round.length,
        function(btn)
            return btn .. "s"
        end
    )
end

return Menu.new()
