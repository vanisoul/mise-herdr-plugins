-- Shared helpers for the herdr package manager hooks.
--
-- A package name is a GitHub source in the form herdr accepts:
--   owner/repo            -> herdr plugin install owner/repo
--   owner/repo/sub/dir    -> herdr plugin install owner/repo/sub/dir
-- A pinned version is a Git ref (tag, branch or commit) passed as --ref.
--
-- Every hook runs the same `herdr plugin` commands against the same
-- per-user registry, so PackageInstalled reports what the actions change.

local cmd = require("cmd")
local json = require("json")

local M = {}

local NULL = json.decode("null")

local function value(v)
    if v == nil or v == NULL then
        return nil
    end
    if type(v) == "string" and v == "" then
        return nil
    end
    return v
end

local function trim(s)
    return (s:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function strip_slashes(s)
    return (s:gsub("^/+", ""):gsub("/+$", ""))
end

-- Parse "owner/repo[/subdir]". Returns the parts, or nil and a message.
function M.parse(name)
    local source = strip_slashes(trim(name or ""):gsub("^github:", ""))
    local owner, repo, subdir = source:match("^([^/]+)/([^/]+)/(.+)$")
    if not owner then
        owner, repo = source:match("^([^/]+)/([^/]+)$")
    end
    if not owner then
        return nil, "invalid herdr package '" .. tostring(name) .. "': expected owner/repo or owner/repo/subdir"
    end
    repo = repo:gsub("%.git$", "")
    -- GitHub owners and repositories are case-insensitive; subdirectories are not.
    local key = (owner .. "/" .. repo):lower()
    if subdir then
        key = key .. "/" .. subdir
    end
    return {
        owner = owner,
        repo = repo,
        subdir = subdir,
        source = subdir and (owner .. "/" .. repo .. "/" .. subdir) or (owner .. "/" .. repo),
        key = key,
    }
end

-- Read herdr's plugin registry and index GitHub installs by source key.
-- Read-only: `herdr plugin list` never changes the registry.
function M.installed()
    local output = cmd.exec("herdr plugin list --json")
    local ok, data = pcall(json.decode, output)
    if not ok or type(data) ~= "table" then
        error("unexpected output from `herdr plugin list --json`: " .. tostring(data))
    end
    local result = value(data.result) or {}
    local plugins = value(result.plugins) or {}

    local by_key = {}
    for _, plugin in ipairs(plugins) do
        local source = value(plugin.source)
        if type(source) == "table" and source.kind == "github" and value(source.owner) and value(source.repo) then
            local key = (source.owner .. "/" .. source.repo):lower()
            local subdir = value(source.subdir)
            if subdir then
                key = key .. "/" .. strip_slashes(subdir)
            end
            by_key[key] = {
                id = plugin.plugin_id,
                version = value(plugin.version),
                requested_ref = value(source.requested_ref),
                resolved_commit = value(source.resolved_commit),
            }
        end
    end
    return by_key
end

-- The installed version to report. Versions are opaque strings compared
-- with ==: a pin matches when it equals the ref the plugin was installed
-- with or the commit that ref resolved to.
function M.reported_version(entry, pin)
    if pin then
        if pin == entry.requested_ref or pin == entry.resolved_commit then
            return pin
        end
        return entry.requested_ref or entry.resolved_commit
    end
    return entry.version or entry.requested_ref or entry.resolved_commit
end

-- mise treats differently spelled keys as separate requests. Reject two
-- spellings of one source that ask for different refs, so the result does
-- not depend on declaration order.
function M.check_conflicts(packages)
    local seen, conflicts = {}, {}
    for _, request in ipairs(packages) do
        local pkg = M.parse(request.name)
        if pkg then
            local version = request.version or "latest"
            local first = seen[pkg.key]
            if not first then
                seen[pkg.key] = { name = request.name, version = version }
            elseif first.version ~= version then
                table.insert(conflicts, first.name .. " = " .. first.version .. " vs " .. request.name .. " = " .. version)
            end
        end
    end
    if #conflicts > 0 then
        error("conflicting herdr declarations for the same plugin; spell each source one way:\n  "
            .. table.concat(conflicts, "\n  "))
    end
end

function M.pin_matches(entry, pin)
    return pin == nil or M.reported_version(entry, pin) == pin
end

function M.install(pkg, ref)
    local env = { HERDR_SOURCE = pkg.source }
    local command = 'herdr plugin install --yes "$HERDR_SOURCE"'
    if ref then
        env.HERDR_REF = ref
        command = 'herdr plugin install --yes --ref "$HERDR_REF" "$HERDR_SOURCE"'
    end
    cmd.exec(command, { env = env })
end

-- Refetches the ref recorded at install time, so a pinned branch moves
-- and a pinned tag or commit stays where it is.
function M.update(id)
    cmd.exec('herdr plugin update --yes "$HERDR_PLUGIN"', { env = { HERDR_PLUGIN = id } })
end

function M.uninstall(id)
    cmd.exec('herdr plugin uninstall "$HERDR_PLUGIN"', { env = { HERDR_PLUGIN = id } })
end

function M.spec(pkg, ref)
    return ref and (pkg.source .. "@" .. ref) or pkg.source
end

-- Run fn once per source, keep going after a failure, and fail the batch
-- at the end so mise still re-reads the packages that did change. Two
-- spellings of one source (same version, see check_conflicts) run once.
function M.each(packages, fn)
    local failures, done = {}, {}
    for _, request in ipairs(packages) do
        local pkg, err = M.parse(request.name)
        local ok = pkg ~= nil
        if ok and done[pkg.key] then
            print("skipping " .. request.name .. ": same plugin as " .. done[pkg.key])
        elseif ok then
            done[pkg.key] = request.name
            ok, err = pcall(fn, request, pkg)
        end
        if not ok then
            table.insert(failures, request.name .. ": " .. tostring(err))
        end
    end
    if #failures > 0 then
        error(#failures .. " herdr plugin(s) failed:\n  " .. table.concat(failures, "\n  "))
    end
end

return M
