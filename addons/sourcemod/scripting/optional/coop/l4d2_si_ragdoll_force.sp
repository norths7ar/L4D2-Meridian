#pragma semicolon 1
#pragma newdecls required

#include <sourcemod>
#include <sdkhooks>
#include <dhooks>

// Adapted from Sir's l4d2_ragdoll_tweaks (Competitive Rework 92a47c9b).
// Keep the engine's survivor_death_model for defibrillation and normal corpse cleanup.
#define GAMEDATA_FILE "l4d2_ragdoll_tweaks"
#define TEAM_INFECTED 3

ConVar g_hForce;
bool g_bGunfireDeath[MAXPLAYERS + 1];
int g_iInflictor, g_iAttacker, g_iDamageType;

public Plugin myinfo =
{
	name = "[L4D2] SI Ragdoll Force",
	author = "Sir, Northstar",
	description = "Scales the death impulse of Special Infected killed by gunfire.",
	version = "1.0",
	url = "https://github.com/SirPlease/L4D2-Competitive-Rework"
};

public void OnPluginStart()
{
	GameData data = new GameData(GAMEDATA_FILE);
	if (data == null)
		SetFailState("Missing gamedata: %s", GAMEDATA_FILE);

	g_iInflictor = GetOffsetOrFail(data, "CTakeDamageInfo::m_hInflictor");
	g_iAttacker = GetOffsetOrFail(data, "CTakeDamageInfo::m_hAttacker");
	g_iDamageType = GetOffsetOrFail(data, "CTakeDamageInfo::m_bitsDamageType");
	DynamicDetour detour = DynamicDetour.FromConf(data, "CTerrorPlayer::CreateRagdollEntity");
	delete data;
	if (detour == null || !detour.Enable(Hook_Pre, OnCreateRagdoll))
		SetFailState("Failed to detour CTerrorPlayer::CreateRagdollEntity");
	delete detour;

	g_hForce = CreateConVar("l4d2_si_ragdoll_force", "1.0", "Gunfire impulse on SI death relative to stock L4D2.", _, true, 0.0);
	for (int client = 1; client <= MaxClients; client++)
	{
		if (IsClientInGame(client))
			OnClientPutInServer(client);
	}
}

int GetOffsetOrFail(GameData data, const char[] name)
{
	int offset = data.GetOffset(name);
	if (offset == -1)
		SetFailState("Missing offset: %s", name);
	return offset;
}

public void OnClientPutInServer(int client)
{
	g_bGunfireDeath[client] = false;
	SDKHook(client, SDKHook_Spawn, OnSpawn);
	SDKHook(client, SDKHook_OnTakeDamagePost, OnTakeDamagePost);
}

Action OnSpawn(int client)
{
	g_bGunfireDeath[client] = false;
	return Plugin_Continue;
}

MRESReturn OnCreateRagdoll(int client, DHookParam params)
{
	g_bGunfireDeath[client] = false;
	if (GetClientTeam(client) != TEAM_INFECTED)
		return MRES_Ignored;

	// Explosive ammo uses its own force; mounted guns pass the gun as inflictor.
	int type = params.GetObjectVar(1, g_iDamageType, ObjectValueType_Int);
	if (!(type & DMG_BULLET) || (type & DMG_PHYSGUN))
		return MRES_Ignored;

	int inflictor = params.GetObjectVar(1, g_iInflictor, ObjectValueType_Ehandle);
	g_bGunfireDeath[client] = inflictor >= 1 && inflictor <= MaxClients
		&& inflictor == params.GetObjectVar(1, g_iAttacker, ObjectValueType_Ehandle);
	return MRES_Ignored;
}

void OnTakeDamagePost(int victim, int attacker, int inflictor, float damage, int damagetype)
{
	// The client normally builds the body from the player's m_vecForce. Event_Killed
	// fills that field after CreateRagdollEntity, so wait until the damage call returns.
	if (!g_bGunfireDeath[victim])
		return;

	g_bGunfireDeath[victim] = false;
	ScaleForce(victim);
	int ragdoll = GetEntPropEnt(victim, Prop_Send, "m_hRagdoll");
	if (ragdoll != -1)
		ScaleForce(ragdoll);
}

void ScaleForce(int entity)
{
	float force[3];
	GetEntPropVector(entity, Prop_Send, "m_vecForce", force);
	ScaleVector(force, g_hForce.FloatValue);
	SetEntPropVector(entity, Prop_Send, "m_vecForce", force);
}
