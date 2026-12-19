local herdr = require("herdr")

-- ctx.packages holds installed requests only, current ones included.
-- A request named on the command line arrives without its configured pin,
-- so an unpinned request updates in place and keeps any recorded ref.
function PLUGIN:PackageUpgrade(ctx)
    local installed = herdr.installed()

    herdr.each(ctx.packages, function(request, pkg)
        local entry = installed[pkg.key]
        if not entry then
            error("not installed; run `mise bootstrap packages apply`")
        end
        if not herdr.pin_matches(entry, request.version) then
            local spec = herdr.spec(pkg, request.version)
            if ctx.dry_run then
                print("would reinstall " .. spec)
            else
                print("reinstalling " .. spec)
                herdr.install(pkg, request.version)
            end
        elseif ctx.dry_run then
            print("would update " .. pkg.source .. " (" .. entry.id .. ")")
        else
            print("updating " .. pkg.source .. " (" .. entry.id .. ")")
            herdr.update(entry.id)
        end
    end)
end
