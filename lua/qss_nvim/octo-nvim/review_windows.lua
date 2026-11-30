-- In an Octo review, a FileEntry records the ids of the two diff windows only
-- when it creates its buffers. When a diff window closes, for example after
-- `:q` in a comment buffer, octo opens a new window, but the FileEntry of the
-- current file keeps the id of the closed window. The next comment then fails
-- with "Cannot find diff window <id>".
--
-- setup() wraps FileEntry:get_win and FileEntry:get_alternative_win. When the
-- FileEntry is the current file of the current review, the wrappers copy the
-- window ids of the review layout into the FileEntry first.
--
-- With use_local_fs, octo calls update_layout_for_current_file on each
-- BufEnter. When `:wq` closes a diff window, BufEnter fires in the next window
-- while Neovim still closes the diff window. octo then splits a window to
-- rebuild the layout, and Neovim refuses the split with E242. setup() delays
-- update_layout_for_current_file until the close is complete.
--
-- update_layout_for_current_file reloads the diff, and the reload runs
-- `:doautocmd BufEnter`, which calls update_layout_for_current_file again. If
-- each call scheduled a new update, the updates would never stop and would
-- move the cursor back on each event loop tick. So the delayed update ignores
-- the BufEnter events that it causes, and calls that arrive before the delayed
-- update runs share the same delayed update.
--
-- When the cursor leaves a line with review comments, octo runs
-- FileEntry:show_diff, which also runs `:doautocmd BufEnter`. The reload of an
-- update then scrolls the code window one line up with `<C-y>`. With a large
-- 'scrolloff', the scroll pushes the cursor back onto the commented line. So
-- the delayed update does nothing while the two review windows are valid and
-- the current window of the review already shows the current file.
local M = {}

---@return boolean
local function layout_shows_current_buffer()
    local layout = require('octo.reviews').get_current_layout()
    if not layout then
        return false
    end
    local file = layout:get_current_file()
    if not file then
        return false
    end
    local windows_valid = vim.api.nvim_win_is_valid(layout.left_winid)
        and vim.api.nvim_win_is_valid(layout.right_winid)
    local win = vim.api.nvim_get_current_win()
    local buf = vim.api.nvim_get_current_buf()
    local in_review_window = win == layout.left_winid or win == layout.right_winid
    local shows_file = buf == file.left_bufid or buf == file.right_bufid
    local layout_is_current = in_review_window and shows_file
    return windows_valid and layout_is_current
end

local function defer_layout_update()
    local octo = require('octo')
    local update = octo.update_layout_for_current_file
    if type(update) ~= 'function' then
        vim.notify('octo.nvim has no update_layout_for_current_file any more:'
            .. ' `:wq` in a review comment can fail with E242', vim.log.levels.WARN)
        return
    end
    local scheduled = false
    local running = false
    octo.update_layout_for_current_file = function()
        if scheduled or running then
            return
        end
        scheduled = true
        vim.schedule(function()
            scheduled = false
            if layout_shows_current_buffer() then
                return
            end
            running = true
            local ok, err = pcall(update)
            running = false
            if not ok then
                error(err, 0)
            end
        end)
    end
end

function M.setup()
    defer_layout_update()
    local FileEntry = require('octo.reviews.file-entry').FileEntry
    for _, name in ipairs({ 'get_win', 'get_alternative_win' }) do
        local original = FileEntry[name]
        if type(original) ~= 'function' then
            vim.notify('octo.nvim has no FileEntry:' .. name .. ' any more:'
                .. ' a closed diff window can still break review comments', vim.log.levels.WARN)
            return
        end
        FileEntry[name] = function(self, split)
            local layout = require('octo.reviews').get_current_layout()
            if layout and layout:get_current_file() == self then
                self.left_winid = layout.left_winid
                self.right_winid = layout.right_winid
            end
            return original(self, split)
        end
    end
end

return M
