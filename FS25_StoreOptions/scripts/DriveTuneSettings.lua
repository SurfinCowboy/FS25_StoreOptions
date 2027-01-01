-- =============================================================
-- DriveTuneSettings.lua  -  optional per-player settings file
-- =============================================================
-- Reads modSettings/FS25_SCG_StoreOptions/settings.xml if it exists. Nobody needs it:
-- without the file every setting stays at its default. The game gives each mod
-- its own settings folder and only tells us where while our scripts load
-- (g_currentModSettingsDirectory, mods.lua:929-930), so the path is worked out
-- right here and remembered for the reload command.
--
-- RENAME (2026-11-07): the mod was FS25_DriveTune. Its folder name comes from
-- the zip name (mods.lua:930: g_modSettingsDirectory .. modName .. "/"), so an
-- existing file still sits in modSettings/FS25_DriveTune/. We look in the new
-- folder first and fall back to the old one.
-- 2026-12-31 (0.9.16.1): FS25_StoreOptions became FS25_SCG_StoreOptions, so
-- there are two old folders; the newest one with a file wins.
--
-- Example settings.xml:
--   <driveTune>
--       <showTractionMessages>true</showTractionMessages>
--   </driveTune>
--
-- Console (~ key, developer mode): dtReloadSettings re-reads the file in game.
-- This is also where the planned price multiplier will go.
-- =============================================================

DriveTuneSettings = {}

-- Defaults, used when the file or a line in it is missing.
DriveTuneSettings.DEFAULTS = {
    showTractionMessages = false,   -- "Wheelspin" / "Traction control active" pop-ups (Surfin's stream build)
}

-- Remembered while our scripts load; nil if the game gave us no settings folder.
DriveTuneSettings.newPath = g_currentModSettingsDirectory ~= nil and (g_currentModSettingsDirectory .. "settings.xml") or nil
DriveTuneSettings.oldPaths = {}
for _, oldName in ipairs({ "FS25_StoreOptions", "FS25_DriveTune" }) do
    if g_modSettingsDirectory ~= nil then
        table.insert(DriveTuneSettings.oldPaths, g_modSettingsDirectory .. oldName .. "/settings.xml")
    end
end
DriveTuneSettings.path = DriveTuneSettings.newPath


-- The file to read: the new folder if a file is there, else the old one if a
-- file is there, else the new path (so "no settings file at ..." names it).
function DriveTuneSettings.resolvePath()
    local newPath = DriveTuneSettings.newPath
    if newPath ~= nil and fileExists(newPath) then
        return newPath
    end
    for _, oldPath in ipairs(DriveTuneSettings.oldPaths) do
        if fileExists(oldPath) then
            return oldPath
        end
    end
    return newPath
end


-- Reads the file (again). Returns a one-line summary for the log or console.
function DriveTuneSettings.load()
    -- start from the defaults, so a line removed from the file goes back to its default
    for key, value in pairs(DriveTuneSettings.DEFAULTS) do
        DriveTuneSettings[key] = value
    end

    local path = DriveTuneSettings.resolvePath()
    DriveTuneSettings.path = path
    if path == nil then
        return "[DriveTune] no settings folder available; using defaults"
    end
    if not fileExists(path) then
        return string.format("[DriveTune] no settings file at %s; using defaults", path)
    end

    local xml = loadXMLFile("DriveTuneSettings", path)
    if xml == nil or xml == 0 then
        return string.format("[DriveTune] could not read %s; using defaults", path)
    end

    local value = getXMLBool(xml, "driveTune.showTractionMessages")
    if value ~= nil then
        DriveTuneSettings.showTractionMessages = value
    end
    delete(xml)

    local note = ""
    if path ~= DriveTuneSettings.newPath then
        note = " (folder of an older name; it can be moved to modSettings/" .. tostring(g_currentModName) .. "/)"
    end
    return string.format("[DriveTune] settings loaded from %s (traction messages %s)%s",
        path, DriveTuneSettings.showTractionMessages and "ON" or "off", note)
end


-- Console command handler. The game prints whatever text it returns.
function DriveTuneSettings:consoleReloadSettings()
    local summary = DriveTuneSettings.load()
    print(summary)
    return summary
end


-- First read at game start. Only speaks up when there IS a file, so players
-- without one get a quiet log.
local summary = DriveTuneSettings.load()
if DriveTuneSettings.path ~= nil and fileExists(DriveTuneSettings.path) then
    print(summary)
end

addConsoleCommand("dtReloadSettings", "Re-read DriveTune's settings.xml from modSettings", "consoleReloadSettings", DriveTuneSettings)
