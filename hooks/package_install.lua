local herdr = require("herdr")

function PLUGIN:PackageInstall(ctx)
    local requests = herdr.requests(ctx.packages)
    for _, pkg in ipairs(requests) do
        if pkg.version then
            error("Herdr packages only support latest: " .. pkg.id)
        end
    end
    for _, pkg in ipairs(requests) do
        if ctx.dry_run then
            print("would install Herdr plugin " .. pkg.id .. " from " .. pkg.source)
        else
            herdr.install(pkg)
        end
    end
end
