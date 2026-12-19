local herdr = require("herdr")

function PLUGIN:PackageInstalled(ctx)
    local installed = herdr.installed()

    local results = {}
    for _, request in ipairs(ctx.packages) do
        local entry = installed[herdr.parse(request.name).key]
        table.insert(results, {
            name = request.name,
            state = entry and "installed" or "missing",
            version = entry and herdr.reported_version(entry, request.version) or nil,
        })
    end
    return { packages = results }
end
