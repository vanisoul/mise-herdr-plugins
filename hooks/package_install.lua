local herdr = require("herdr")

function PLUGIN:PackageInstall(ctx)
    for _, request in ipairs(ctx.packages) do
        local pkg = herdr.parse(request.name)
        local spec = herdr.spec(pkg, request.version)
        if ctx.dry_run then
            print("would install " .. spec)
        else
            print("installing " .. spec)
            herdr.install(pkg, request.version)
        end
    end
end
