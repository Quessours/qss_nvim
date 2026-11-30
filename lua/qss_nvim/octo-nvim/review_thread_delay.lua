-- In an Octo review, octo calls show_review_threads of
-- octo.reviews.thread-panel on each CursorMoved. When the cursor is on a line
-- with review comments, the call shows the comment thread in the other diff
-- window. When the cursor moves quickly over a file, each commented line on
-- the way shows its thread for a moment.
--
-- setup() wraps show_review_threads. While no comment thread is visible, the
-- wrapper waits until the cursor stays still for SHOW_DELAY_MS, and only then
-- calls octo. octo reads the cursor line at that moment, so a commented line
-- that the cursor only passed over shows no thread. While a comment thread is
-- visible, the wrapper calls octo at once, so the thread hides without a
-- delay. A call that asks octo to jump into the thread window also runs at
-- once.
--
-- setup() must run after the other modules that wrap show_review_threads, so
-- that the delayed call runs their wrappers too.
local M = {}

local SHOW_DELAY_MS = 250

---@return boolean
local function thread_visible()
    local layout = require('octo.reviews').get_current_layout()
    if not layout then
        return false
    end
    local file = layout:get_current_file()
    if not file then
        return false
    end
    local diff_buffers = { [file.left_bufid] = true, [file.right_bufid] = true }
    for _, winid in ipairs({ layout.left_winid, layout.right_winid }) do
        local shows_other_buffer = vim.api.nvim_win_is_valid(winid)
            and not diff_buffers[vim.api.nvim_win_get_buf(winid)]
        if shows_other_buffer then
            return true
        end
    end
    return false
end

function M.setup()
    local thread_panel = require('octo.reviews.thread-panel')
    local original = thread_panel.show_review_threads
    if type(original) ~= 'function' then
        vim.notify('octo.nvim has no thread-panel show_review_threads any more:'
            .. ' review comments show without a delay', vim.log.levels.WARN)
        return
    end
    local timer = assert(vim.uv.new_timer())
    thread_panel.show_review_threads = function(jump_to_buffer)
        timer:stop()
        local show_now = jump_to_buffer or thread_visible()
        if show_now then
            return original(jump_to_buffer)
        end
        timer:start(SHOW_DELAY_MS, 0, vim.schedule_wrap(function()
            original(false)
        end))
    end
end

return M
