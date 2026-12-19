local herdr = require("herdr")

-- mise sends only plugins it installed and no config declares; remove
-- exactly those. Dry runs never reach this hook.
function PLUGIN:PackageUninstall(ctx)
    local installed = herdr.installed()

    herdr.each(ctx.packages, function(_, pkg)
        local entry = installed[pkg.key]
        if entry then
            print("uninstalling " .. pkg.source .. " (" .. entry.id .. ")")
            herdr.uninstall(entry.id)
        else
            print("skipping " .. pkg.source .. ": already removed")
        end
    end)
end
