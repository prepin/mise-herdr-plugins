local cmd = require("cmd")
local json = require("json")

local M = {}

local function valid_source(source)
    local owner, repo, subdir = source:match("^([^/]+)/([^/]+)(.*)$")
    if not owner or not owner:match("^[A-Za-z0-9][A-Za-z0-9._-]*$")
        or not repo:match("^[A-Za-z0-9._-]+$") or repo == "." or repo == ".."
    then
        return false
    end
    if subdir:find("[:\\%c]") or subdir:find("//", 1, true) or subdir:sub(-1) == "/" then
        return false
    end
    for segment in subdir:gmatch("[^/]+") do
        if segment == "." or segment == ".." then
            return false
        end
    end
    return true
end

function M.requests(packages)
    local requests = {}
    local sources = {}
    for _, pkg in ipairs(packages) do
        local id, source = pkg.name:match("^([A-Za-z0-9._:-]+)=(.+)$")
        if not id or #id > 120 or not valid_source(source) then
            error("Invalid Herdr package " .. ("%q"):format(pkg.name) ..
                ": expected <manifest-id>=<owner>/<repo>[/subdir]")
        end
        if sources[id] and sources[id] ~= source then
            error("More than one source declared for Herdr plugin " .. id)
        end
        sources[id] = source
        requests[#requests + 1] = { name = pkg.name, id = id, source = source, version = pkg.version }
    end
    return requests
end

function M.inventory()
    local output = cmd.exec('sh "$MISE_HERDR_DIR/lib/herdr.sh"', {
        env = { MISE_HERDR_DIR = RUNTIME.pluginDirPath },
    })
    local installed = {}
    for _, plugin in ipairs(json.decode(output)) do
        installed[plugin.plugin_id] = plugin
    end
    return installed
end

function M.install(pkg)
    local home = os.getenv("HOME") or ""
    if not home:match("^/") then
        error("Set HOME to the absolute path of the Herdr user's home directory")
    end
    -- Use the home directory inode so separate mise projects share a lock without a lock file.
    cmd.exec('flock --close -- "$HOME" sh "$MISE_HERDR_DIR/lib/herdr.sh" "$MISE_HERDR_ID" "$MISE_HERDR_SOURCE"', {
        env = {
            MISE_HERDR_DIR = RUNTIME.pluginDirPath,
            MISE_HERDR_ID = pkg.id,
            MISE_HERDR_SOURCE = pkg.source,
        },
    })
end

return M
