local herdr = require("herdr")

function PLUGIN:PackageUpgrade(ctx)
    local installed = ctx.dry_run and {} or herdr.installed()

    for _, request in ipairs(ctx.packages) do
        local pkg = herdr.parse(request.name)
        if request.version then
            -- A pinned ref stays where it is; change the pin to move it.
            print("skipping " .. herdr.spec(pkg, request.version) .. ": pinned")
        elseif ctx.dry_run then
            print("would upgrade " .. pkg.source)
        else
            local entry = installed[pkg.key]
            if not entry then
                error("herdr plugin " .. pkg.source .. " is not installed")
            end
            if entry.requested_ref then
                -- Installed from a ref earlier: reinstall to follow the default branch.
                print("reinstalling " .. pkg.source .. " from its default branch")
                herdr.install(pkg, nil)
            else
                print("upgrading " .. pkg.source .. " (" .. entry.id .. ")")
                herdr.update(entry.id)
            end
        end
    end
end
