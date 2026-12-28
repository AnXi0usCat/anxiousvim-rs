-- Negative control for the language runner: one intentional assertion
-- failure. The runner requires exit code 1, the harness completion marker
-- with failed=1, and the FAIL line - proving assertion failures propagate
-- while infrastructure failures (timeouts, crashes) are reported separately.

local helper_root = assert(os.getenv("ANXIOUSVIM_TEST_ROOT"), "ANXIOUSVIM_TEST_ROOT not set")
local t = dofile(helper_root .. "/tests/test_helper.lua")
t.setup("probe-assert")

t.test("intentional failure", function()
    t.assertEquals(1, 2, "expected values differ")
end)

t.finish()