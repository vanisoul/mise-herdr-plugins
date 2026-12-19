local herdr = require("herdr")

-- Installs missing plugins, and reinstalls plugins at another ref.
-- herdr has no package metadata to refresh, so ctx.update needs no work.
function PLUGIN:PackageInstall(ctx)
    herdr.each(ctx.packages, function(request, pkg)
        local spec = herdr.spec(pkg, request.version)
        if ctx.dry_run then
            print("would install " .. spec)
        else
            print("installing " .. spec)
            herdr.install(pkg, request.version)
        end
    end)
end
