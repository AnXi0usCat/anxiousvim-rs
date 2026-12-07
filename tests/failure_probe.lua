-- Negative control: proves that failed assertions make the test process
-- exit with a non-zero code. scripts/test.sh runs this suite and expects
-- it to FAIL; if it ever exits 0, the harness itself is broken.

local t = require("tests.test_helper")

t.setup("failure-probe")

t.test("intentional failure (this test must fail)", function()
    t.assertEquals(1, 2, "one is not two")
end)

t.finish()