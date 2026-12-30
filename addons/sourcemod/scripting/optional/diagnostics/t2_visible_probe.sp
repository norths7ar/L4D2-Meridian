#pragma semicolon 1
#pragma newdecls required

#include <sourcemod>
#include <meridian>

public Plugin myinfo =
{
	name = "T2 Visible Probe",
	author = "Northstar",
	description = "Observe T2 weapon_spawn_visible events and the same entity one frame later",
	version = "0.1.0",
	url = MERIDIAN_URL
};

static const char TIER_TWO[][] =
{
	"rifle", "rifle_ak47", "rifle_desert", "rifle_sg552",
	"autoshotgun", "shotgun_spas",
	"hunting_rifle", "sniper_military", "sniper_awp", "sniper_scout"
};

char g_log[PLATFORM_MAX_PATH];
int g_round;
int g_sequence;

public void OnPluginStart()
{
	BuildPath(Path_SM, g_log, sizeof(g_log), "logs/t2_visible.log");
	HookEvent("round_start_pre_entity", RoundStarted, EventHookMode_PostNoCopy);
	HookEvent("weapon_spawn_visible", WeaponVisible, EventHookMode_Pre);
}

public void OnMapEnd()
{
	g_round = 0;
}

// m_nRoundNumber only increments in Scavenge. Zero means we joined mid-round.
public void RoundStarted(Event event, const char[] name, bool dontBroadcast)
{
	g_round++;
}

bool IsTierTwo(const char[] alias)
{
	for (int i; i < sizeof(TIER_TWO); i++)
		if (StrEqual(alias, TIER_TWO[i])) return true;
	return false;
}

void Snapshot(int entity, char[] text, int length)
{
	char classname[64], model[PLATFORM_MAX_PATH];
	GetEntityClassname(entity, classname, sizeof(classname));
	int id = -1;
	if (HasEntProp(entity, Prop_Send, "m_weaponID"))
		id = GetEntProp(entity, Prop_Send, "m_weaponID");
	if (HasEntProp(entity, Prop_Data, "m_ModelName"))
		GetEntPropString(entity, Prop_Data, "m_ModelName", model, sizeof(model));

	float pos[3];
	GetEntPropVector(entity, Prop_Data, "m_vecAbsOrigin", pos);
	FormatEx(text, length, "class=%s weaponID=%d model=%s pos=(%.1f %.1f %.1f)",
		classname, id, model, pos[0], pos[1], pos[2]);
}

public Action WeaponVisible(Event event, const char[] name, bool dontBroadcast)
{
	char alias[64];
	event.GetString("weaponname", alias, sizeof(alias));
	if (!IsTierTwo(alias)) return Plugin_Continue;

	int subject = event.GetInt("subject");
	int userid = event.GetInt("userid");
	int client = GetClientOfUserId(userid);
	char map[PLATFORM_MAX_PATH], player[MAX_NAME_LENGTH] = "<unknown>";
	GetCurrentMap(map, sizeof(map));
	if (client && IsClientInGame(client))
	{
		GetClientName(client, player, sizeof(player));
		ReplaceString(player, sizeof(player), "\n", " ");
		ReplaceString(player, sizeof(player), "\r", " ");
	}

	int ref = INVALID_ENT_REFERENCE;
	char state[448] = "invalid";
	if (subject > MaxClients && subject < GetMaxEntities() && IsValidEdict(subject))
	{
		ref = EntIndexToEntRef(subject);
		Snapshot(subject, state, sizeof(state));
	}

	int seq = ++g_sequence;
	LogToFileEx(g_log, "event=%d tick=%d map=%s round=%d userid=%d player=\"%s\" weaponname=%s subject=%d ref=%d %s",
		seq, GetGameTickCount(), map, g_round, userid, player, alias, subject, ref, state);

	// Never follow the raw index: a replacement can reuse the same edict slot.
	DataPack data = new DataPack();
	data.WriteCell(seq);
	data.WriteCell(ref);
	RequestFrame(NextFrameSnapshot, data);
	return Plugin_Continue;
}

public void NextFrameSnapshot(DataPack data)
{
	data.Reset();
	int seq = data.ReadCell();
	int ref = data.ReadCell();
	delete data;

	char state[448] = "invalid_at_event";
	if (ref != INVALID_ENT_REFERENCE)
	{
		int entity = EntRefToEntIndex(ref);
		if (entity == INVALID_ENT_REFERENCE) strcopy(state, sizeof(state), "gone");
		else Snapshot(entity, state, sizeof(state));
	}
	LogToFileEx(g_log, "next=%d tick=%d ref=%d %s", seq, GetGameTickCount(), ref, state);
}
