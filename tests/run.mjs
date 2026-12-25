// Runs tests/spec/*_spec.lua on fengari (a Lua VM in JavaScript) with the busted subset in tests/support/mini_busted.lua,
// for machines without Lua / busted. CI runs the same specs with real busted on Lua 5.4 (.github/workflows/lua-tests.yml).
// Usage (from tests/): bun install && bun run test [name filter...]
import { readdirSync, readFileSync } from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { lua, lauxlib, lualib, to_luastring } from "fengari";

const repoRoot = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");
process.chdir(repoRoot);

const filters = process.argv.slice(2);
const specs = readdirSync("tests/spec")
    .filter((file) => file.endsWith("_spec.lua"))
    .filter((file) => filters.length === 0 || filters.some((filter) => file.includes(filter)))
    .sort()
    .map((file) => `tests/spec/${file}`);

if (specs.length === 0) {
    console.error(`No spec matches ${filters.join(", ")}`);
    process.exit(1);
}

const L = lauxlib.luaL_newstate();
lualib.luaL_openlibs(L);
lua.lua_pushboolean(L, 1);
lua.lua_setglobal(L, to_luastring("MINI_BUSTED_EMBEDDED"));
// fengari has no io library: specs read source text (tests/support/cfx.lua loadGameFile) through this
lua.lua_register(L, to_luastring("MINI_BUSTED_READ_FILE"), (state) => {
    try {
        lua.lua_pushstring(state, new Uint8Array(readFileSync(lua.lua_tojsstring(state, 1))));
        return 1;
    } catch (error) {
        lua.lua_pushnil(state);
        lua.lua_pushstring(state, to_luastring(String(error.message)));
        return 2;
    }
});

if (lauxlib.luaL_loadfile(L, to_luastring("tests/support/run_specs.lua")) !== lua.LUA_OK) {
    console.error(lua.lua_tojsstring(L, -1));
    process.exit(1);
}
// Room for one argument per spec (a new state guarantees only LUA_MINSTACK = 20 free slots)
if (!lua.lua_checkstack(L, specs.length + 1)) {
    console.error("Too many specs for the Lua stack");
    process.exit(1);
}
for (const spec of specs) {
    lua.lua_pushstring(L, to_luastring(spec));
}
if (lua.lua_pcall(L, specs.length, 1, 0) !== lua.LUA_OK) {
    console.error(lua.lua_tojsstring(L, -1));
    process.exit(1);
}
process.exit(lua.lua_tointeger(L, -1) === 0 ? 0 : 1);
