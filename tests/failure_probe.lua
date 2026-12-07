-- Negative control: proves that failed assertions make the test process
-- exit with a non-zero code. scripts/test.sh runs this suite and expects
-- it to FAIL; if it ever exits 0, the harness itself is broken.

local helper_root = vim.env.ANXIOUSVIM_TEST_ROOT
if not helper_root then
    error("ANXIOUSVIM_TEST_ROOT is not set; run this suite via scripts/test.sh")
end
local t = dofile(helper_root .. "/tests/test_helper.lua")

t.setup("failure-probe")

t.test("intentional failure (this test must fail)", function()
    t.assertEquals(1, 2, "one is not two")
end)

t.finish()