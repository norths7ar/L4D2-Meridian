#pragma semicolon 1
#pragma newdecls required

#include <sourcemod>
#include <meridian>
#include <sdktools>
#include <left4dhooks>

// Original AutoWipe 1.2 rationale:
// This plugin was created because of a Hard12 bug where one or more survivors were not taking damage while pinned
// by special infected. Only a currently fully pinned team receives automatic rescue.
#define TEAM_SURVIVOR 2
#define TEAM_INFECTED 3
#define ZOMBIECLASS_TANK 8

public Plugin myinfo =
{
    name = "AutoWipe",
    author = "Breezy, 海洋空氣, Northstar",
    description = "Rescues survivors when a new pin completes a team-wide pin.",
    version = "1.6.4",
    url = MERIDIAN_URL
};

ConVar g_cvEnabled;
ConVar g_cvWipeDamage;
ConVar g_cvMaxIncaps;
ConVar g_cvReviveHealth;

bool g_bLeftSafeArea;
Handle g_hWipeTimer;
int g_iPinHealth[MAXPLAYERS + 1];
int g_iCarryUser[MAXPLAYERS + 1];
int g_iPendingAttacker[MAXPLAYERS + 1];

public void OnPluginStart()
{
    g_cvEnabled = CreateConVar("autowipe_enable", "0", "Enable AutoWipe.", FCVAR_NOTIFY, true, 0.0, true, 1.0);
    g_cvEnabled.AddChangeHook(OnAutoWipeChanged);
    HookEvent("round_start", Event_DisableAutoWipe, EventHookMode_PostNoCopy);
    HookEvent("map_transition", Event_DisableAutoWipe, EventHookMode_PostNoCopy);
    HookEvent("mission_lost", Event_DisableAutoWipe, EventHookMode_PostNoCopy);
    HookEvent("round_end", Event_DisableAutoWipe, EventHookMode_PostNoCopy);

    HookEvent("tongue_release", Event_PinEnd);
    HookEvent("pounce_end", Event_PinEnd);
    HookEvent("jockey_ride_end", Event_PinEnd);
    HookEvent("charger_pummel_start", Event_PummelStart);
    HookEvent("charger_pummel_end", Event_PinEnd);
    HookEvent("player_spawn", Event_ResetPlayer);
    HookEvent("player_death", Event_ResetPlayer);
    // Team changes also occur during bot takeover; replacement transfers the pin.
    HookEvent("player_bot_replace", Event_PlayerReplace);
    HookEvent("bot_player_replace", Event_PlayerReplace);

    g_cvWipeDamage = CreateConVar("autowipe_wipe_damage", "40", "Minimum total health loss since the current pin began when AutoWipe rescues a standing survivor.", FCVAR_NOTIFY, true, 0.0, true, 100.0);
    g_cvMaxIncaps = FindConVar("survivor_max_incapacitated_count");
    g_cvReviveHealth = FindConVar("survivor_revive_health");
}

public void OnMapStart()
{
    g_bLeftSafeArea = L4D_HasAnySurvivorLeftSafeArea();
    ResetPins();
}

public void OnMapEnd()
{
    g_bLeftSafeArea = false;
    g_hWipeTimer = null; // TIMER_FLAG_NO_MAPCHANGE owns its destruction.
}

public void Event_DisableAutoWipe(Event event, const char[] name, bool dontBroadcast)
{
    g_bLeftSafeArea = false;
    delete g_hWipeTimer;
    ResetPins();
}

void ResetPin(int client)
{
    g_iPinHealth[client] = 0;
    g_iCarryUser[client] = 0;
    g_iPendingAttacker[client] = 0;
}

void ResetPins()
{
    for (int client = 1; client <= MaxClients; client++) ResetPin(client);
}

public void OnClientDisconnect(int client)
{
    ResetPin(client);
}

public void Event_ResetPlayer(Event event, const char[] name, bool dontBroadcast)
{
    int client = GetClientOfUserId(event.GetInt("userid"));
    if (client > 0) ResetPin(client);
}

public void Event_PlayerReplace(Event event, const char[] name, bool dontBroadcast)
{
    int player = GetClientOfUserId(event.GetInt("player"));
    int bot = GetClientOfUserId(event.GetInt("bot"));
    if (player == 0 || bot == 0) return;
    int source = StrEqual(name, "player_bot_replace") ? player : bot;
    int target = source == player ? bot : player;
    g_iPinHealth[target] = g_iPinHealth[source];
    g_iCarryUser[target] = g_iCarryUser[source];
    g_iPendingAttacker[target] = g_iPendingAttacker[source];
    ResetPin(source);
}

// Capture before the engine starts the control action, not its notification
// event, which can already be after the first impact damage.
public Action L4D_OnPouncedOnSurvivor(int victim, int attacker)
{
    StartPin(victim, attacker);
    return Plugin_Continue;
}

public Action L4D_OnGrabWithTongue(int victim, int attacker)
{
    StartPin(victim, attacker);
    return Plugin_Continue;
}

public Action L4D2_OnJockeyRide(int victim, int attacker)
{
    StartPin(victim, attacker);
    return Plugin_Continue;
}

public Action L4D2_OnStartCarryingVictim(int victim, int attacker)
{
    StartPin(victim, attacker);
    return Plugin_Continue;
}

public Action L4D2_OnPummelVictim(int attacker, int victim)
{
    StartPin(victim, attacker, true);
    return Plugin_Continue;
}

void StartPin(int client, int attacker, bool pummel = false)
{
    if (!IsSurvivor(client) || !IsPlayerAlive(client)) return;
    int attackerUser = GetClientUserId(attacker);
    // A Charger queues its pummel even when the carry has already ended.
    // Keep the original health snapshot and never grant a second trigger.
    if (pummel && g_iCarryUser[client] == attackerUser) return;
    g_iPendingAttacker[client] = IsPinned(client) ? 0 : attackerUser;
    g_iPinHealth[client] = GetClientHealth(client) + RoundToFloor(L4D_GetTempHealth(client));
    g_iCarryUser[client] = 0;
}

public void L4D_OnPouncedOnSurvivor_Post(int victim, int attacker)
{
    ConfirmPin(victim, attacker, "m_pounceAttacker");
}

public void L4D_OnGrabWithTongue_Post(int victim, int attacker)
{
    ConfirmPin(victim, attacker, "m_tongueOwner");
}

public void L4D2_OnJockeyRide_Post(int victim, int attacker)
{
    ConfirmPin(victim, attacker, "m_jockeyAttacker");
}

public void L4D2_OnStartCarryingVictim_Post(int victim, int attacker)
{
    // charger_carry_start fires before the engine sets m_carryAttacker.
    ConfirmPin(victim, attacker, "m_carryAttacker", true);
}

public void Event_PummelStart(Event event, const char[] name, bool dontBroadcast)
{
    // L4D2_OnPummelVictim only queues the attack. It can still be interrupted.
    ConfirmPin(GetClientOfUserId(event.GetInt("victim")), GetClientOfUserId(event.GetInt("userid")), "m_pummelAttacker");
}

public void Event_PinEnd(Event event, const char[] name, bool dontBroadcast)
{
    int client = GetClientOfUserId(event.GetInt("victim"));
    if (client <= 0) return;
    delete g_hWipeTimer;
    ResetPin(client);
}

// Native checkpoint transitions skip player_left_start_area. The post forward
// excludes exit attempts blocked by ready-up.
public void L4D_OnFirstSurvivorLeftSafeArea_Post(int client)
{
    g_bLeftSafeArea = L4D_HasAnySurvivorLeftSafeArea();
}

public void OnAutoWipeChanged(ConVar convar, const char[] oldValue, const char[] newValue)
{
    if (!IsEnabled()) delete g_hWipeTimer;
}

void ConfirmPin(int victim, int attacker, const char[] ownerProp, bool carry = false)
{
    if (!IsSurvivor(victim) || !IsPlayerAlive(victim) || !IsInfected(attacker)) return;
    if (GetEntPropEnt(victim, Prop_Send, ownerProp) != attacker) return;
    int attackerUser = GetClientUserId(attacker);
    if (carry) g_iCarryUser[victim] = attackerUser;
    if (g_iPendingAttacker[victim] != attackerUser) return;
    g_iPendingAttacker[victim] = 0;

    // Only a successful new pin can start the delay. Losing a teammate can
    // make IsTeamPinned() true, but must never grant a rescue on its own.
    if (!g_bLeftSafeArea || !IsEnabled() || g_cvMaxIncaps == null || g_cvMaxIncaps.IntValue == 0) return;
    if (!IsTeamPinned()) return;
    delete g_hWipeTimer;
    g_hWipeTimer = CreateTimer(1.0, Timer_AutoWipe, _, TIMER_FLAG_NO_MAPCHANGE);
}

public Action Timer_AutoWipe(Handle timer)
{
    g_hWipeTimer = null;
    if (g_bLeftSafeArea && IsEnabled() && IsTeamPinned())
    {
        WipeSurvivors();
    }

    return Plugin_Stop;
}

void WipeSurvivors()
{
    // kill_rewards owns this switch; challenge.sp announces the linked +20 on player changes.
    // Keep the configured base cost unchanged; only settlement includes the healing surcharge.
    ConVar killHealth = FindConVar("kill_rewards_health_enable");
    int wipeDamage = g_cvWipeDamage.IntValue;
    if (killHealth != null && killHealth.BoolValue) wipeDamage += 20;

    // Capture settlement before releasing attackers: release callbacks can change health/state.
    bool wasIncapped[MAXPLAYERS + 1];
    int health[MAXPLAYERS + 1], reviveCounts[MAXPLAYERS + 1], penalties[MAXPLAYERS + 1];
    float tempHealth[MAXPLAYERS + 1];
    for (int client = 1; client <= MaxClients; client++)
    {
        if (!IsSurvivor(client) || !IsPlayerAlive(client)) continue;
        wasIncapped[client] = IsIncapacitated(client);
        health[client] = GetClientHealth(client);
        tempHealth[client] = L4D_GetTempHealth(client);
        int lostHealth = g_iPinHealth[client] - health[client] - RoundToFloor(tempHealth[client]);
        if (lostHealth < 0 || g_iPinHealth[client] == 0) lostHealth = 0;
        penalties[client] = wipeDamage - lostHealth;
        if (penalties[client] < 0) penalties[client] = 0;
        reviveCounts[client] = GetEntProp(client, Prop_Send, "m_currentReviveCount");
    }
    ResetPins();
    // Release attackers before restoring survivors, regardless of client slot order.
    // Their normal death handling ends pins/carries; an active Tank is preserved.
    for (int attacker = 1; attacker <= MaxClients; attacker++)
    {
        if (IsInfected(attacker) && IsPlayerAlive(attacker)
            && GetEntProp(attacker, Prop_Send, "m_zombieClass") != ZOMBIECLASS_TANK)
        {
            ForcePlayerSuicide(attacker);
        }
    }

    for (int client = 1; client <= MaxClients; client++)
    {
        if (IsSurvivor(client) && IsPlayerAlive(client))
        {
            // Only top up the loss from this pin; never restore already lost health.
            int standingHealth = health[client];
            float standingTempHealth = tempHealth[client];
            int remainingHealth = standingHealth - penalties[client];
            float remainingTotal = standingTempHealth + float(remainingHealth);

            // OnRevived restores the hidden secondary weapon and charges this
            // natural incap on revival, including the resulting third-strike state.
            // Keep that engine result; do not also apply the standing rescue fee.
            int reviveCount = reviveCounts[client];
            if (wasIncapped[client])
            {
                L4D_ReviveSurvivor(client);
                SetEntityHealth(client, 1);
                L4D_SetTempHealth(client, g_cvReviveHealth.FloatValue);
                continue;
            }

            if (remainingHealth >= 1)
            {
                SetEntityHealth(client, remainingHealth);
                L4D_SetTempHealth(client, standingTempHealth);
            }
            else if (remainingTotal >= 1.0)
            {
                SetEntityHealth(client, 1);
                L4D_SetTempHealth(client, remainingTotal - 1.0);
            }
            else
            {
                // Not enough total health remains: consume one incap and apply revive health.
                reviveCount++;
                SetEntProp(client, Prop_Send, "m_currentReviveCount", reviveCount);
                SetEntityHealth(client, 1);

                if (reviveCount == g_cvMaxIncaps.IntValue)
                {
                    SetEntProp(client, Prop_Send, "m_isGoingToDie", 1);
                    SetEntProp(client, Prop_Send, "m_bIsOnThirdStrike", 1);
                }
                else if (reviveCount > g_cvMaxIncaps.IntValue)
                {
                    ForcePlayerSuicide(client);
                    continue;
                }

                if (g_cvReviveHealth != null)
                {
                    L4D_SetTempHealth(client, g_cvReviveHealth.FloatValue);
                }
            }
        }
    }
}

bool IsEnabled()
{
    return g_cvEnabled.BoolValue;
}

bool IsTeamPinned()
{
    // True only when every living survivor is held by a special infected.
    bool foundAliveSurvivor;
    for (int client = 1; client <= MaxClients; client++)
    {
        if (IsSurvivor(client) && IsPlayerAlive(client))
        {
            foundAliveSurvivor = true;
            if (!IsPinned(client))
            {
                return false;
            }
        }
    }
    return foundAliveSurvivor;
}

bool IsPinned(int client)
{
    // Bridge only a confirmed carry into its queued pummel. A queued attack
    // without a preceding carry does not count until charger_pummel_start.
    if (g_iCarryUser[client] != 0)
    {
        int charger = GetClientOfUserId(g_iCarryUser[client]);
        if (IsInfected(charger) && IsPlayerAlive(charger) && L4D2_GetQueuedPummelVictim(charger) == client)
            return true;
    }
    return GetEntPropEnt(client, Prop_Send, "m_tongueOwner") > 0
        || GetEntPropEnt(client, Prop_Send, "m_pounceAttacker") > 0
        || GetEntPropEnt(client, Prop_Send, "m_pummelAttacker") > 0
        || GetEntPropEnt(client, Prop_Send, "m_carryAttacker") > 0
        || GetEntPropEnt(client, Prop_Send, "m_jockeyAttacker") > 0;
}

bool IsIncapacitated(int client)
{
    return IsSurvivor(client) && (GetEntProp(client, Prop_Send, "m_isIncapacitated") > 0
        || GetEntProp(client, Prop_Send, "m_isHangingFromLedge") > 0 || !IsPlayerAlive(client));
}

bool IsSurvivor(int client)
{
    return IsValidClient(client) && GetClientTeam(client) == TEAM_SURVIVOR;
}

bool IsInfected(int client)
{
    return IsValidClient(client) && GetClientTeam(client) == TEAM_INFECTED;
}

bool IsValidClient(int client)
{
    return client > 0 && client <= MaxClients && IsClientInGame(client);
}
