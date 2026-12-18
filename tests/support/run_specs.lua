-- luacheck: ignore
-- Runs spec files with tests/support/mini_busted.lua (no busted needed). From the repository root:
--   lua tests/support/run_specs.lua tests/spec/validation_spec.lua [more specs...]   (Lua 5.3 / 5.4)
--   cd tests && bun install && bun run test                                          (fengari, see tests/run.mjs)
package.path = "./tests/?.lua;./tests/?/init.lua;" .. package.path

local runner = require("support.mini_busted")
local failures = runner.run({ ... })

-- Embedded in tests/run.mjs: the exit code is set there from the return value
if not MINI_BUSTED_EMBEDDED then
    os.exit(failures == 0 and 0 or 1)
end
return failures
