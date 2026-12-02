local _, ns = ...

-- The hide conditions both the reminders and the Cooldown Manager's rows offer: a state of the
-- character during which a ticked box hides something. holds: whether the character is in that state
-- now; events: the game's events that say it may have changed. Each feature has its own options for
-- them and hears the events only while one of its boxes is ticked. (The reminders' combat and maximum
-- level conditions are theirs alone.)
local HideConditions = {
    resting = { events = { "PLAYER_UPDATE_RESTING" },
        holds = function() return IsResting() == true end },
    mounted = { events = { "PLAYER_MOUNT_DISPLAY_CHANGED" },
        holds = function() return IsMounted() == true end },
    -- Releasing the spirit fires PLAYER_ALIVE, still a ghost; PLAYER_UNGHOST ends it. A flight path
    -- takes the character's control and gives it back on landing; UnitOnTaxi may turn true only
    -- after PLAYER_CONTROL_LOST, so UPDATE_BONUS_ACTIONBAR, on which the game's own early-landing
    -- button asks it, asks again.
    deadOrFlying = { events = { "PLAYER_DEAD", "PLAYER_ALIVE", "PLAYER_UNGHOST", "PLAYER_CONTROL_LOST",
            "PLAYER_CONTROL_GAINED", "UPDATE_BONUS_ACTIONBAR" },
        holds = function() return UnitIsDeadOrGhost("player") == true or UnitOnTaxi("player") == true end },
    -- In no party or raid of any kind (IsInGroup without a category: the player's own group or an
    -- instance's); a raid of one is a group.
    solo = { events = { "GROUP_ROSTER_UPDATE" },
        holds = function() return not IsInGroup() end },
}
ns.HideConditions = HideConditions

-- A feature's condition: the shared one's events and test, with the feature's own fields (its option,
-- its strings) added.
function HideConditions.With(name, fields)
    local condition = HideConditions[name]
    fields.events, fields.holds = condition.events, condition.holds
    return fields
end
