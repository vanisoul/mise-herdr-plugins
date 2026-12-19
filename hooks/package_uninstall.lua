local herdr = require("herdr")

function PLUGIN:PackageUninstall(ctx)
    local installed = herdr.installed()

    for _, request in ipairs(ctx.packages) do
        local pkg = herdr.parse(request.name)
        local entry = installed[pkg.key]
        if entry then
            print("uninstalling " .. pkg.source .. " (" .. entry.id .. ")")
            herdr.uninstall(entry.id)
        else
            print("skipping " .. pkg.source .. ": not installed")
        end
    end
end
