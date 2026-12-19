local herdr = require("herdr")

-- Read-only: reports every request, never installs or prompts.
function PLUGIN:PackageInstalled(ctx)
    herdr.check_conflicts(ctx.packages)
    local installed = herdr.installed()

    local results = {}
    for _, request in ipairs(ctx.packages) do
        -- An invalid name is reported missing so the other packages keep
        -- their status; PackageInstall then fails it with the reason.
        local pkg = herdr.parse(request.name)
        local entry = pkg and installed[pkg.key]
        table.insert(results, {
            name = request.name,
            state = entry and "installed" or "missing",
            version = entry and herdr.reported_version(entry, request.version) or nil,
        })
    end
    return { packages = results }
end
