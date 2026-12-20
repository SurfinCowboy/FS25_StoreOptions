-- =============================================================
-- SoSettingsMenu.lua  -  the Store Options rows in ESC > Settings > General
-- =============================================================
-- Built the way our own FS25_FlexibleContracts does it
-- (FlexibleContractsSettings.lua, Surfin's code): the game has no "add a mod
-- setting" call, so we clone one of the page's own rows, point it at us and put
-- the copy back into the page. Its lessons, kept here:
--   1. Cloned rows need FRESH focus ids, or keyboard/controller navigation
--      breaks for the whole page.
--   2. The rows must be handed to the FocusManager when the page is shown.
--   3. Values must be pushed in when the page opens; it never asks for them.
--   4. BinaryOptionElement and CheckedOptionElement are siblings; a value row
--      (3 choices) must be cloned from a row that is neither.
-- The whole install runs in a pcall: losing the rows is survivable, taking the
-- ESC menu down with them is not.
--
-- Switching a module Off while vehicles use it asks first (YesNoDialog,
-- gameSource2 YesNoDialog.lua:8-22; the answer comes back as (target, yes)).
-- No = the row flips back. Everything takes effect at once (SoSettings.lua).
-- The file is written when the game saves, together with the vehicles.
-- =============================================================

SoSettingsMenu = {}
SoSettingsMenu.TAG = "[StoreOptions]"
SoSettingsMenu.CONTROLS = {}

-- Our translation, or the English fallback if the key is missing. 0.9.9.5:
-- asks the game's own I18N:hasText (gameSource2 I18N.lua:194-210; our mod's
-- g_i18n falls through to it and sees our texts) instead of looking for its
-- "Missing '...' in l10n" answer.
local function text(key, fallback)
    if g_i18n ~= nil and g_i18n:hasText(key) then
        return g_i18n:getText(key)
    end
    return fallback
end


local function tryCall(obj, methodName, ...)
    if obj == nil or type(obj[methodName]) ~= "function" then
        return nil
    end
    local ok, result = pcall(obj[methodName], obj, ...)
    return ok and result or nil
end


SoSettingsMenu.OPTIONS = {
    {
        id = "so_engineTuning", kind = "boolean",
        titleKey = "SO_settings_engine", title = "Engine tuning",
        tipKey = "SO_settings_engine_tip", tip = "Engine power, top speed and chassis rows. Off puts every tuned vehicle back to stock at once and hides the rows in the shop. Each vehicle's choice is kept for when you switch it back on.",
    },
    {
        id = "so_capacity", kind = "boolean",
        titleKey = "SO_settings_capacity", title = "Capacity & unloading",
        tipKey = "SO_settings_capacity_tip", tip = "Custom capacity, Unloading speed, the instant tip side, fast filling from pallets and unloading into one pallet. Switching it reloads the vehicles you changed as you go back to the game. Off: cargo above a tank's stock size is lost.",
    },
    {
        id = "so_workSpeed", kind = "boolean",
        titleKey = "SO_settings_workSpeed", title = "Working speed",
        tipKey = "SO_settings_workSpeed_tip", tip = "The Working speed row for implements. Off puts every implement back to its stock working speed at once and hides the row in the shop. Each choice is kept for when you switch it back on.",
    },
    {
        id = "so_workWidth", kind = "boolean",
        titleKey = "SO_settings_workWidth", title = "Working width",
        tipKey = "SO_settings_workWidth_tip", tip = "The Working width row for tools without section control. Off puts every widened tool back to its stock width at once and hides the row in the shop. Each choice is kept for when you switch it back on.",
    },
    {
        id = "so_usage", kind = "boolean",
        titleKey = "SO_settings_usage", title = "Usage",
        tipKey = "SO_settings_usage_tip", tip = "The Usage row for sprayers, slurry tankers, spreaders and seeders: how much they use, from x0.1 to x5 (always free). The field is treated the same either way. Off puts every machine back to its stock usage at once and hides the row in the shop. Each choice is kept for when you switch it back on.",
    },
    {
        id = "so_weight", kind = "boolean",
        titleKey = "SO_settings_ballast", title = "Ballast & weights",
        tipKey = "SO_settings_ballast_tip", tip = "The Ballast row for tractors and other driven vehicles (Auto adds weight as engine power goes up) and the Weight row for hang-on weights. Off puts every vehicle back to its stock weight at once and hides the rows in the shop. Each choice is kept for when you switch it back on.",
    },
    {
        id = "so_cargoWeight", kind = "choice",
        titleKey = "SO_settings_weight", title = "Cargo weight",
        tipKey = "SO_settings_weight_tip", tip = "Weight of the cargo in enlarged tanks. Real: every liter weighs what it should. Reduced: the bigger the tank, the less each liter weighs (a full tank weighs as many stock loads as the square root of its size factor). None: no cargo weight.",
        values = SoSettings.WEIGHTS,
        labels = {
            { key = "SO_weight_real", fallback = "Real" },
            { key = "SO_weight_reduced", fallback = "Reduced" },
            { key = "SO_weight_none", fallback = "None" },
        },
    },
    {
        id = "so_pricing", kind = "choice",
        titleKey = "SO_settings_pricing", title = "Option prices",
        tipKey = "SO_settings_pricing_tip", tip = "Free: every Store Options row is free. Paid: engine power, bigger tanks, working width and heavier hang-on weights cost a realistic price (working speed, unloading speed, usage, top speed, chassis and tractor ballast stay free). Upgrades already on your vehicles are never charged.",
        values = SoSettings.PRICINGS,
        labels = {
            { key = "SO_pricing_free", fallback = "Free" },
            { key = "SO_pricing_paid", fallback = "Paid" },
        },
    },
}


-- -------------------------------------------------------------
-- Cloning helpers (FlexibleContractsSettings.lua:137-294)
-- -------------------------------------------------------------

local function updateFocusIds(element)
    if element == nil then
        return
    end
    element.focusId = FocusManager:serveAutoFocusId()
    for _, child in pairs(element.elements) do
        updateFocusIds(child)
    end
end


local function isa(element, class)
    if type(element) ~= "table" or type(element.isa) ~= "function" or class == nil then
        return false
    end
    local ok, result = pcall(element.isa, element, class)
    return ok and result == true
end


local function isTwoStateControl(control)
    return isa(control, BinaryOptionElement) or isa(control, CheckedOptionElement)
end


local function findBooleanTemplate(settingsPage, settingsLayout)
    if type(settingsLayout.elements) == "table" then
        for _, box in ipairs(settingsLayout.elements) do
            if type(box) == "table" and type(box.elements) == "table" and isa(box.elements[1], CheckedOptionElement) then
                return box
            end
        end
    end
    return settingsPage.checkWoodHarvesterAutoCutBox
end


local function findChoiceTemplate(settingsLayout)
    if type(settingsLayout.elements) ~= "table" then
        return nil
    end
    for _, box in ipairs(settingsLayout.elements) do
        if type(box) == "table" and type(box.elements) == "table" then
            local control = box.elements[1]
            if isa(control, MultiTextOptionElement) and not isTwoStateControl(control) then
                return box
            end
        end
    end
    return nil
end


local function addSectionHeader(settingsPage, settingsLayout, title)
    if type(settingsLayout.elements) == "table" then
        for _, element in ipairs(settingsLayout.elements) do
            if type(element) == "table" and element.name == "sectionHeader" then
                local clone = element:clone(settingsLayout)
                if clone ~= nil then
                    tryCall(clone, "setText", title)
                    clone.focusId = FocusManager:serveAutoFocusId()
                    table.insert(settingsPage.controlsList, clone)
                    return clone
                end
            end
        end
    end
    if TextElement == nil then
        return nil
    end
    local header = TextElement.new()
    header:applyProfile("fs25_settingsSectionHeader", true)
    tryCall(header, "setText", title)
    header.name = "sectionHeader"
    settingsLayout:addElement(header)
    return header
end


local function finishRow(settingsPage, box, control, option, callbackName)
    box.id = option.id .. "box"
    control.target = SoSettingsMenu
    control.id = option.id
    control:setCallback("onClickCallback", callbackName)
    control:setDisabled(false)
    if control.elements[1] ~= nil then
        tryCall(control.elements[1], "setText", text(option.tipKey, option.tip))
    end
    if box.elements[2] ~= nil then
        tryCall(box.elements[2], "setText", text(option.titleKey, option.title))
    end
    updateFocusIds(box)
    table.insert(settingsPage.controlsList, box)
end


local function addBooleanRow(settingsPage, settingsLayout, option)
    local original = findBooleanTemplate(settingsPage, settingsLayout)
    if original == nil then
        print(string.format("%s settings: no on/off row to copy; '%s' skipped", SoSettingsMenu.TAG, option.id))
        return nil
    end
    local box = original:clone(settingsLayout)
    if box == nil or box.elements[1] == nil then
        print(string.format("%s settings: copying an on/off row failed for '%s'", SoSettingsMenu.TAG, option.id))
        return nil
    end
    local control = box.elements[1]
    control:setTexts({ g_i18n:getText("ui_off"), g_i18n:getText("ui_on") })
    finishRow(settingsPage, box, control, option, "onBooleanChanged")
    return control
end


local function addChoiceRow(settingsPage, settingsLayout, option)
    local original = findChoiceTemplate(settingsLayout)
    if original == nil then
        print(string.format("%s settings: no value row to copy; '%s' skipped", SoSettingsMenu.TAG, option.id))
        return nil
    end
    local box = original:clone(settingsLayout)
    if box == nil or box.elements[1] == nil then
        print(string.format("%s settings: copying a value row failed for '%s'", SoSettingsMenu.TAG, option.id))
        return nil
    end
    local control = box.elements[1]
    if isTwoStateControl(control) then
        tryCall(box, "delete")
        return nil
    end
    local labels = {}
    for _, label in ipairs(option.labels) do
        table.insert(labels, text(label.key, label.fallback))
    end
    control:setTexts(labels)
    finishRow(settingsPage, box, control, option, "onChoiceChanged")
    return control
end


-- -------------------------------------------------------------
-- Values
-- -------------------------------------------------------------

local function optionById(id)
    for _, option in ipairs(SoSettingsMenu.OPTIONS) do
        if option.id == id then
            return option
        end
    end
    return nil
end


-- The tip under a row (finishRow puts the same text there at first).
local function setTip(control, tip)
    if control ~= nil and control.elements ~= nil and control.elements[1] ~= nil then
        tryCall(control.elements[1], "setText", tip)
    end
end


local function isLoaded(modName)
    return g_modIsLoaded ~= nil and modName ~= nil and g_modIsLoaded[modName] == true
end


-- Push the current settings into the rows (page opened, or a "No" answered).
function SoSettingsMenu.refresh()
    local engine = SoSettingsMenu.CONTROLS.so_engineTuning
    if engine ~= nil then
        tryCall(engine, "setIsChecked", SoSettings.isEngineOn())
    end
    local capacity = SoSettingsMenu.CONTROLS.so_capacity
    if capacity ~= nil then
        tryCall(capacity, "setIsChecked", SoSettings.isCapacityOn())
        -- 0.9.11.0: say which vehicles use an old mod's row instead (the switch itself stays usable)
        local option = optionById("so_capacity")
        local tip = text(option.tipKey, option.tip)
        if SoValueConfig ~= nil and isLoaded(SoValueConfig.OLD_CAPACITY_MOD) then
            tip = tip .. " " .. text("SO_settings_capacity_oldCapacity",
                "Vehicles that have Adjustable Fill Level Advanced's capacity row use that row instead.")
        end
        if SoValueConfig ~= nil and isLoaded(SoValueConfig.OLD_UNLOADING_MOD) then
            tip = tip .. " " .. text("SO_settings_capacity_oldUnloading",
                "Vehicles that have Adjustable Unloading Speed's row use that row instead.")
        end
        setTip(capacity, tip)
    end
    local workSpeed = SoSettingsMenu.CONTROLS.so_workSpeed
    if workSpeed ~= nil then
        tryCall(workSpeed, "setIsChecked", SoSettings.isWorkSpeedOn())
        -- 0.9.11.0 (Surfin, 2026-11-15): Off and greyed out while Adjust Working
        -- Speed is loaded, the way Flexible Contracts does it.
        local blocked = SoSettings.isWorkSpeedBlocked()
        tryCall(workSpeed, "setDisabled", blocked)
        local option = optionById("so_workSpeed")
        setTip(workSpeed, blocked and text("SO_settings_workSpeed_blocked",
            "Off while Adjust Working Speed is installed. Remove it from this save's mods and your implements' settings carry over to this row.")
            or text(option.tipKey, option.tip))
    end
    local workWidth = SoSettingsMenu.CONTROLS.so_workWidth
    if workWidth ~= nil then
        tryCall(workWidth, "setIsChecked", SoSettings.isWorkWidthOn())
    end
    local usage = SoSettingsMenu.CONTROLS.so_usage
    if usage ~= nil then
        tryCall(usage, "setIsChecked", SoSettings.isUsageOn())
    end
    local ballast = SoSettingsMenu.CONTROLS.so_weight
    if ballast ~= nil then
        tryCall(ballast, "setIsChecked", SoSettings.isWeightOn())
    end
    local weight = SoSettingsMenu.CONTROLS.so_cargoWeight
    if weight ~= nil then
        local current = SoSettings.getCargoWeight()
        for i, mode in ipairs(SoSettings.WEIGHTS) do
            if mode == current then
                tryCall(weight, "setState", i)
            end
        end
    end
    local pricing = SoSettingsMenu.CONTROLS.so_pricing
    if pricing ~= nil then
        for i, mode in ipairs(SoSettings.PRICINGS) do
            if mode == SoSettings.getPricing() then
                tryCall(pricing, "setState", i)
            end
        end
    end
    -- 0.9.14.1 (Surfin, 2026-11-23): in multiplayer only the host or an admin may
    -- change these rows; for everyone else they are greyed out.
    local locked = not SoSettings.canChange()
    for _, option in ipairs(SoSettingsMenu.OPTIONS) do
        local control = SoSettingsMenu.CONTROLS[option.id]
        if control ~= nil then
            if locked then
                tryCall(control, "setDisabled", true)
                setTip(control, text("SO_settings_lockedMP", "Multiplayer: only the host or an admin can change this."))
            elseif option.id ~= "so_workSpeed" then   -- working speed: greyed by its own rule above
                tryCall(control, "setDisabled", false)
                if option.id ~= "so_capacity" then   -- capacity: its tip was set above
                    setTip(control, text(option.tipKey, option.tip))
                end
            end
        end
    end
end


-- The question before switching a module Off. `apply` runs on Yes.
local function confirmOff(count, textKey, fallback, apply)
    if count == 0 or YesNoDialog == nil or YesNoDialog.show == nil then
        apply()
        return
    end
    local message = string.format(text(textKey, fallback), count)
    SoSettingsMenu.pendingApply = apply
    local dialog = YesNoDialog.show(SoSettingsMenu.onWarningAnswered, SoSettingsMenu, message,
        text("SO_warn_title", "Store Options"), text("SO_warn_yes", "Switch off"), text("SO_warn_no", "Keep on"))
    if dialog == nil then
        SoSettingsMenu.pendingApply = nil
        apply()
    end
end


-- 0.9.9.1 (Surfin, 2026-11-09, on stream: "every time I clicked no, it kept
-- popping the message back up"). First guess was a leftover click landing on
-- the row; that was wrong (Esc did it too). The real cause and fix are in
-- releaseHeldInput below (0.9.9.3). This short guard after an answer stays
-- as a harmless safety net.
SoSettingsMenu.IGNORE_AFTER_ANSWER = 300   -- ms

function SoSettingsMenu:onWarningAnswered(yes)
    local apply = SoSettingsMenu.pendingApply
    SoSettingsMenu.pendingApply = nil
    SoSettingsMenu.ignoreUntil = (g_time or 0) + SoSettingsMenu.IGNORE_AFTER_ANSWER
    if yes and apply ~= nil then
        apply()
    end
    SoSettingsMenu.refresh()
end


local function isLeftoverClick()
    return SoSettingsMenu.ignoreUntil ~= nil and g_time ~= nil and g_time < SoSettingsMenu.ignoreUntil
end


-- THE REAL CAUSE (0.9.9.3, found with the call stacks of the 0.9.9.2
-- diagnostic build, Surfin's log 2026-11-09 22:27): our rows are BinaryOption
-- switches. A mouse DOWN on one sets isLeftButtonPressed and flips it
-- (MultiTextOptionElement.lua gameSource 1.25 :448/453); the warning opens on
-- that same press, takes the mouse UP, and the switch never hears it
-- (:457-460 would clear it). So the switch thinks the button is still held and
-- its update keeps sending "left" = Off every repeat delay (:559-576 ->
-- BinaryOptionElement:inputLeft :206-214), 0.4-0.6 s after each answer, Esc
-- included. Fix: let go of it the way the game's own mouse-up does.
local function releaseHeldInput(element)
    if type(element) ~= "table" then
        return
    end
    element.isLeftButtonPressed = false
    element.isRightButtonPressed = false
    element.delayTime = math.huge
    if element.leftButtonElement ~= nil then
        tryCall(element.leftButtonElement, "setPressed", false)
    end
    if element.rightButtonElement ~= nil then
        tryCall(element.rightButtonElement, "setPressed", false)
    end
    tryCall(element, "releaseInput")
end


-- Right after the capacity switch (Surfin, 2026-11-08: "having the message pop up
-- while in the settings menu, right after they click yes"): the side messages
-- at the edge of the screen are hidden while a menu is open, so this uses the
-- game's own info box (InfoDialog.show, gameSource2 InfoDialog.lua:8-19).
function SoSettingsMenu.showReloadNote()
    if InfoDialog == nil or InfoDialog.show == nil or SoSettings.pendingReload == nil then
        return
    end
    local ok, affected = pcall(SoSettings.collectReload, SoSettings.pendingReload)
    if not ok or affected == nil or #affected == 0 then
        return
    end
    InfoDialog.show(string.format(text("SO_info_reload",
        "When you close the menu, %d vehicle(s) reload with the new setting. The game pauses for a few seconds while they do."), #affected))
end


local function setCapacityAndNote(isOn)
    SoSettings.change("capacity", isOn)
    SoSettingsMenu.showReloadNote()
end


function SoSettingsMenu:onBooleanChanged(state, element)
    local id = element ~= nil and element.id or nil
    local isOn = state == CheckedOptionElement.STATE_CHECKED
    -- A switch never needs a held-button repeat, and our warning / info boxes
    -- open on the press and would swallow the release (see releaseHeldInput).
    releaseHeldInput(element)
    if isLeftoverClick() or SoSettingsMenu.pendingApply ~= nil then
        -- the click that answered the question, or a click while it is open
        SoSettingsMenu.refresh()
        return
    end
    if not SoSettings.canChange() then
        SoSettingsMenu.refresh()   -- 0.9.14.1: greyed in multiplayer; put the row back
        return
    end
    -- 0.9.14.1: every switch goes through SoSettings.change, which also tells
    -- the other players (or asks the server, on a joined admin's PC).
    if id == "so_engineTuning" then
        if isOn then
            SoSettings.change("engineTuning", true)
        else
            confirmOff(#SoSettings.getTunedVehicles(), "SO_warn_engine",
                "%d vehicle(s) have engine tuning. Switching it off puts them back to stock power, speed and chassis right away. Their choices are kept for when you switch it back on.",
                function() SoSettings.change("engineTuning", false) end)
        end
    elseif id == "so_capacity" then
        if isOn then
            setCapacityAndNote(true)
        else
            confirmOff(#SoSettings.getCapacityVehicles(), "SO_warn_capacity",
                "%d vehicle(s) have a custom capacity or unloading speed. Switching it off reloads them at stock size as you go back to the game, and any cargo above a tank's stock size is LOST. Their choices are kept for when you switch it back on.",
                function() setCapacityAndNote(false) end)
        end
    elseif id == "so_workSpeed" then
        if SoSettings.isWorkSpeedBlocked() then
            SoSettingsMenu.refresh()   -- greyed out (0.9.11.0); put it back to Off
            return
        end
        -- Nothing is lost either way, so no warning (Surfin, 2026-11-08); a
        -- short message shows once the menu is closed (SoSettings.queueNotice).
        SoSettings.change("workSpeed", isOn)
    elseif id == "so_workWidth" then
        SoSettings.change("workWidth", isOn)   -- live, no warning (0.9.8.0)
    elseif id == "so_usage" then
        SoSettings.change("usage", isOn)   -- live, no warning (0.9.11.0)
    elseif id == "so_weight" then
        SoSettings.change("weight", isOn)   -- live, no warning, nothing lost (0.9.15.0)
    end
end


function SoSettingsMenu:onChoiceChanged(state, element)
    if not SoSettings.canChange() then
        SoSettingsMenu.refresh()   -- 0.9.14.1: greyed in multiplayer; put the row back
        return
    end
    if element ~= nil and element.id == "so_cargoWeight" then
        local mode = SoSettings.WEIGHTS[state]
        if mode ~= nil then
            SoSettings.change("cargoWeight", mode)
        end
    elseif element ~= nil and element.id == "so_pricing" then
        local mode = SoSettings.PRICINGS[state]
        if mode ~= nil then
            SoSettings.change("pricing", mode)
        end
    end
end


-- -------------------------------------------------------------
-- Install, at mod load (FlexibleContractsSettings.lua:454-552)
-- -------------------------------------------------------------

local function install()
    if g_gui == nil or InGameMenu == nil or SoSettings == nil then
        return false
    end
    local inGameMenu = g_gui.screenControllers[InGameMenu]
    local settingsPage = inGameMenu ~= nil and inGameMenu.pageSettings or nil
    local settingsLayout = settingsPage ~= nil and settingsPage.generalSettingsLayout or nil
    if settingsLayout == nil then
        print(string.format("%s settings: the game's General settings page wasn't found; no Store Options rows", SoSettingsMenu.TAG))
        return false
    end

    addSectionHeader(settingsPage, settingsLayout, text("SO_settings_header", "Store Options"))
    for _, option in ipairs(SoSettingsMenu.OPTIONS) do
        if option.kind == "boolean" then
            SoSettingsMenu.CONTROLS[option.id] = addBooleanRow(settingsPage, settingsLayout, option)
        else
            SoSettingsMenu.CONTROLS[option.id] = addChoiceRow(settingsPage, settingsLayout, option)
        end
    end
    settingsLayout:invalidateLayout()

    if InGameMenuSettingsFrame ~= nil then
        InGameMenuSettingsFrame.onFrameOpen = Utils.appendedFunction(InGameMenuSettingsFrame.onFrameOpen, function()
            SoSettingsMenu.refresh()
        end)
        if InGameMenuSettingsFrame.updateSubCategoryPages ~= nil then
            InGameMenuSettingsFrame.updateSubCategoryPages = Utils.appendedFunction(InGameMenuSettingsFrame.updateSubCategoryPages,
                function(self, state)
                    local subCategoryIndex = tonumber(self.subCategoryPaging.texts[state])
                    if subCategoryIndex == InGameMenuSettingsFrame.SUB_CATEGORY.GENERAL_SETTINGS then
                        SoSettingsMenu.refresh()
                    end
                end)
        end
    end

    -- Registering with the FocusManager any earlier than this does not stick.
    FocusManager.setGui = Utils.appendedFunction(FocusManager.setGui, function(_, gui)
        if gui ~= "ingameMenuSettings" then
            return
        end
        for _, control in pairs(SoSettingsMenu.CONTROLS) do
            if control.focusId == nil or FocusManager.currentFocusData.idToElementMapping[control.focusId] == nil then
                FocusManager:loadElementFromCustomValues(control, nil, nil, false, false)
            end
        end
        settingsLayout:invalidateLayout()
    end)

    local count = 0
    for _ in pairs(SoSettingsMenu.CONTROLS) do
        count = count + 1
    end
    print(string.format("%s settings: %d row(s) added to ESC > Settings > General", SoSettingsMenu.TAG, count))
    return true
end

local ok, err = pcall(install)
if not ok then
    print(string.format("%s settings: could not add the rows to the game's settings: %s", SoSettingsMenu.TAG, tostring(err)))
end
