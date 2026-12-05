local api = vim.api
local settings = require("speedtyper.settings")
local util = require("speedtyper.util")

local BORDER_WIDTH = 2
local EXTRA_SPACE = " " -- at the end of the sentence
local MAX_ENDING_PUNCT_WIDTH = 3 -- "..."
local PAIR_CHANCE = 0.04
local OTHER_PUNCT_CHANCE = 0.25

local ENDING_PUNCT = {
    { value = ".", weight = 60 },
    { value = "?", weight = 15 },
    { value = "!", weight = 15 },
    { value = "...", weight = 7 },
    { value = "!?", weight = 3 },
}
local OTHER_PUNCT = {
    { value = ",", weight = 70 },
    { value = ";", weight = 15 },
    { value = ":", weight = 15 },
}
local SURROUNDING_PUNCT = {
    { value = { '"', '"' }, weight = 40 },
    { value = { "'", "'" }, weight = 25 },
    { value = { "(", ")" }, weight = 25 },
    { value = { "[", "]" }, weight = 10 },
}

---@generic T
---@param items { value: T, weight: number }[]
---@return T
local function pick_weighted(items)
    local total = 0
    for _, item in ipairs(items) do
        total = total + item.weight
    end
    local r = math.random() * total
    for _, item in ipairs(items) do
        r = r - item.weight
        if r <= 0 then
            return item.value
        end
    end
    return items[#items].value
end

---@class speedtyper.text_generator
---@field selected_lang string?
---@field words string[]
---@field last_word_idx integer
---@field randomize boolean
local Text = {}
Text.__index = Text

function Text.new()
    return setmetatable({ words = {}, last_word_idx = 0, randomize = true }, Text)
end

function Text:update_lang()
    local lang = settings:get_selected("language")
    if self.selected_lang == lang and #self.words > 0 then
        return
    end
    self.selected_lang = lang

    local path = ("%s/assets/languages/%s.json"):format(util.get_plugin_path(), lang)
    local words
    local file = io.open(path, "r")
    if file then
        local content = file:read("*a")
        file:close()
        local ok, decoded = pcall(vim.json.decode, content)
        if
            ok
            and type(decoded) == "table"
            and type(decoded.words) == "table"
            and #decoded.words > 0
        then
            words = decoded.words
        end
    end

    if words then
        self.words = words
    else
        self.words = {}
        require("speedtyper.notify").notify(
            ("Invalid language: %s"):format(lang),
            vim.log.levels.ERROR,
            settings:get_selected("notify_method")
        )
    end
end

---@param words string[]
function Text:use_custom_words(words)
    self.words = words
    self.randomize = false
    self.last_word_idx = 0
end

function Text:reset()
    self.words = {}
    self.randomize = true
    self.last_word_idx = 0
end

---@private
---@param max_len integer
---@return integer
local function usable_width(max_len)
    local width = max_len - 2 * BORDER_WIDTH - #EXTRA_SPACE
    if settings.round.text_variant.punctuation then
        width = width - MAX_ENDING_PUNCT_WIDTH
    end
    return width
end

---@param max_len integer
---@return string
function Text:generate_sentence(max_len)
    local width = usable_width(max_len)
    local first = self:get_word()
    if first == "" then
        return ""
    end
    local sentence = Text.start_sentence(first)

    while true do
        local word = self:get_word()
        if word == "" then
            break
        end
        local decorated = Text.maybe_surround(word)
        if api.nvim_strwidth(sentence) + api.nvim_strwidth(decorated) >= width then
            self:unget_word() -- don't lose it when using custom words
            break
        end
        sentence = ("%s%s %s"):format(sentence, Text.get_punctuation(false), decorated)
    end

    return ("%s%s%s"):format(sentence, Text.get_punctuation(true), EXTRA_SPACE)
end

---@param win_width integer
---@param n integer
---@return string[]
function Text:generate_n_words_text(win_width, n)
    local text = {}
    local width = usable_width(win_width)
    local sentence ---@type string?

    for _ = 1, n do
        local word = self:get_word()
        if word == "" then
            break -- custom words exhausted
        end
        if not sentence then
            sentence = Text.start_sentence(word)
        else
            local decorated = Text.maybe_surround(word)
            if api.nvim_strwidth(sentence) + api.nvim_strwidth(decorated) >= width then
                table.insert(
                    text,
                    ("%s%s%s"):format(sentence, Text.get_punctuation(true), EXTRA_SPACE)
                )
                sentence = Text.start_sentence(word)
            else
                sentence = ("%s%s %s"):format(sentence, Text.get_punctuation(false), decorated)
            end
        end
    end

    if sentence then
        -- finish the last sentence
        table.insert(text, ("%s%s"):format(sentence, Text.get_punctuation(true)))
    end
    return text
end

---@param n_lines integer number of lines
---@param max_len integer maximum length of the line
---@return string[]
function Text:generate_n_lines_text(n_lines, max_len)
    local text = {}
    for _ = 1, n_lines do
        table.insert(text, self:generate_sentence(max_len))
    end
    return text
end

---@private
---returns a string representation of a number from range [0, 10000)
---with equal probability for 1-digit, 2-digit, 3-digit and 4-digit numbers
---@return string
function Text.get_number()
    local n_digits = math.random(1, 4)
    return tostring(math.random(0, math.floor(10 ^ n_digits) - 1))
end

---if the numbers modifier is active there is a 10% chance
---for this function to return a number from range [0, 10000).
---Returns "" when there are no words (or custom words are exhausted).
---@return string
function Text:get_word()
    if not self.randomize then
        if self.last_word_idx >= #self.words then
            return ""
        end
        self.last_word_idx = self.last_word_idx + 1
        return self.words[self.last_word_idx]
    end
    if #self.words == 0 then
        return ""
    end
    if settings.round.text_variant.numbers and math.random() < 0.1 then
        return self.get_number()
    end
    return self.words[math.random(#self.words)]
end

---@private
---puts the last word back (custom words only; random words can just be discarded)
function Text:unget_word()
    if not self.randomize and self.last_word_idx > 0 then
        self.last_word_idx = self.last_word_idx - 1
    end
end

---@private
---@param word string
---@return string
function Text.capitalize_word(word)
    return ("%s%s"):format(util.utf_sub(word, 1, 1):upper(), util.utf_sub(word, 2))
end

---@private
---first word of a sentence: capitalized if punctuation is on, never wrapped
---@param word string
---@return string
function Text.start_sentence(word)
    if settings.round.text_variant.punctuation then
        return Text.capitalize_word(word)
    end
    return word
end

---@private
---with punctuation on, occasionally wraps a word in a matching pair like "word" or (word)
---@param word string
---@return string
function Text.maybe_surround(word)
    if not settings.round.text_variant.punctuation or math.random() >= PAIR_CHANCE then
        return word
    end
    local pair = pick_weighted(SURROUNDING_PUNCT)
    return pair[1] .. word .. pair[2]
end

---@private
---if the punctuation modifier is active, returns a weighted random mark
---@param ending boolean if true, always returns an ending mark;
---otherwise a mid-sentence mark with a 25% chance, else ""
---@return string
function Text.get_punctuation(ending)
    if not settings.round.text_variant.punctuation then
        return ""
    end
    if ending then
        return pick_weighted(ENDING_PUNCT)
    elseif math.random() < OTHER_PUNCT_CHANCE then
        return pick_weighted(OTHER_PUNCT)
    end
    return ""
end

return Text.new()
