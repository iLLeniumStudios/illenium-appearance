fx_version "cerulean"
game "gta5"
lua54 "yes"

name "illenium-dump"
description "Dev tool: dumps tattoos, hair fades, freemode drawable counts and ped models of the running game build"
version "1.0.0"

shared_script "shared/patterns.lua"

client_scripts {
    "client/peds_candidates.lua",
    "client/main.lua",
}

server_scripts {
    "server/candidates.lua",
    "server/main.lua",
}
