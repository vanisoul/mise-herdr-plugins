-- Shared helpers for the herdr package manager hooks.
--
-- A package name is a GitHub source in the form herdr accepts:
--   owner/repo            -> herdr plugin install owner/repo
--   owner/repo/sub/dir    -> herdr plugin install owner/repo/sub/dir
-- A pinned version is a Git ref (tag, branch or commit) passed as --ref.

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

-- Parse "owner/repo[/subdir]" into its parts and a case-insensitive key.
function M.parse(name)
    local source = trim(name or ""):gsub("^github:", ""):gsub("/+$", "")
    local owner, repo, subdir = source:match("^([^/]+)/([^/]+)/(.+)$")
    if not owner then
        owner, repo = source:match("^([^/]+)/([^/]+)$")
    end
    if not owner then
        error("invalid herdr package '" .. tostring(name) .. "': expected owner/repo or owner/repo/subdir")
    end
    repo = repo:gsub("%.git$", "")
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
                key = key .. "/" .. subdir:gsub("^/+", ""):gsub("/+$", "")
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

-- The version to report for an installed plugin. A pin matches when it
-- equals the ref it was installed with or the commit it resolved to.
function M.reported_version(entry, pin)
    if pin and (pin == entry.requested_ref or pin == entry.resolved_commit) then
        return pin
    end
    return entry.requested_ref or entry.version or entry.resolved_commit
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

function M.update(id)
    cmd.exec('herdr plugin update --yes "$HERDR_PLUGIN"', { env = { HERDR_PLUGIN = id } })
end

function M.uninstall(id)
    cmd.exec('herdr plugin uninstall "$HERDR_PLUGIN"', { env = { HERDR_PLUGIN = id } })
end

function M.spec(pkg, ref)
    return ref and (pkg.source .. "@" .. ref) or pkg.source
end

return M
