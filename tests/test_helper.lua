-- Minimal assertion harness for the headless integration tests.
--
-- No external test framework: tests are plain Lua files executed by
-- `nvim --headless` (see scripts/test.sh). Failed assertions are collected
-- and make the Neovim process exit with a non-zero code via `cquit 1`.

local M = {}

M.suite = "suite"
M.passed = 0
M.failures = {}

function M.setup(name)
    M.suite = name
end

function M.assertTrue(value, message)
    if not value then
        error(message or ("expected truthy value, got: " .. vim.inspect(value)), 2)
    end
end

function M.assertEquals(actual, expected, message)
    if actual ~= expected then
        error(string.format(
            "%sexpected <%s>, got <%s>",
            message and (message .. ": ") or "",
            vim.inspect(expected),
            vim.inspect(actual)
        ), 2)
    end
end

-- Run one test case. `fn` should call the assertion helpers above;
-- any error raised inside is recorded as a failure.
function M.test(description, fn)
    local ok, err = pcall(fn)
    if ok then
        M.passed = M.passed + 1
        print(("PASS: %s"):format(description))
    else
        table.insert(M.failures, ("%s -- %s"):format(description, tostring(err)))
        print(("FAIL: %s -- %s"):format(description, tostring(err)))
    end
end

-- Print the summary and terminate Neovim.
-- Exits with code 1 if any assertion failed, 0 otherwise.
--
-- Also prints a machine-readable completion marker
-- (HARNESS_DONE <suite> passed=<n> failed=<m>). The test runner uses it
-- to verify that the harness actually reached its completion point, so a
-- crash, early exit or Lua error can never masquerade as a clean run.
function M.finish()
    print(("--- %s: %d passed, %d failed"):format(M.suite, M.passed, #M.failures))
    for _, failure in ipairs(M.failures) do
        print("  FAILURE: " .. failure)
    end
    print(("HARNESS_DONE %s passed=%d failed=%d"):format(M.suite, M.passed, #M.failures))
    if #M.failures > 0 then
        vim.cmd("cquit 1")
    else
        vim.cmd("qa!")
    end
end

return M