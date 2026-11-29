local herdr = require("herdr")

function PLUGIN:PackageInstalled(ctx)
    local requests = herdr.requests(ctx.packages)
    local results = {}
    if #requests == 0 then
        return { packages = results }
    end

    local installed = herdr.inventory()
    for _, pkg in ipairs(requests) do
        local plugin = installed[pkg.id]
        local result = { name = pkg.name, state = plugin and "installed" or "missing" }
        if plugin and type(plugin.version) == "string" and plugin.version ~= "" then
            result.version = plugin.version
        end
        results[#results + 1] = result
    end
    return { packages = results }
end
