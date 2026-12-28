#pragma semicolon 1
#pragma newdecls required

#include <sourcemod>
#include <meridian>
#include <sdktools>
#include <left4dhooks>
#include <player_manager>
#undef REQUIRE_PLUGIN
#include <adminmenu>

bool g_gunsUsed, g_meleeUsed, g_defibUsed;

#include "admin_tools/player_actions.inc"
#include "admin_tools/guns.inc"
#include "admin_tools/melee.inc"
#include "admin_tools/defib.inc"

#define TEAM_INFECTED 3

public Plugin myinfo =
{
	name = "Coop admin tools",
	author = "海洋空氣, Northstar",
	description = "Administrator player operations and emergency controls for Coop",
	version = "1.8.1",
	url = MERIDIAN_URL
};

public void OnPluginStart()
{
	LoadTranslations("admin_tools.phrases");
	InitPlayerActions();
	InitBasicGuns();
	HookEvent("round_start", AdminWeapons_RoundStart, EventHookMode_PostNoCopy);
	RegAdminCmd("sm_guns", CommandGuns, ADMFLAG_CHEATS, "在瞄准的地面生成配置的 T1 武器各一把，全队每回合限一次。");
	RegAdminCmd("sm_melee", CommandMelee, ADMFLAG_CHEATS, "从自身位置掉落一把草叉、一把铁锹和一把撬棍，全队每回合限一次。");
	RegAdminCmd("sm_defib", CommandDefib, ADMFLAG_CHEATS, "正式开局后领取一个电击器，全队每回合限一次。");
	RegAdminCmd("sm_fuck", CommandCleanup, ADMFLAG_BAN, "清理匹配名称的 AI 特感。");
}

public void OnMapStart()
{
	ResetAdminSupplies();
}

public void AdminWeapons_RoundStart(Event event, const char[] name, bool dontBroadcast)
{
	ResetAdminSupplies();
}

void ResetAdminSupplies()
{
	g_gunsUsed = false;
	g_meleeUsed = false;
	g_defibUsed = false;
}

bool AdminWeapons_CanSpawn(int client, const char[] command)
{
	if (client == 0 || !IsClientInGame(client))
	{
		ReplyToCommand(client, "[SM] %t", "AdminGunsInGame");
		return false;
	}
	return CheckCommandAccess(client, command, ADMFLAG_CHEATS);
}

public Action CommandCleanup(int client, int args)
{
	if (args != 1)
	{
		ReplyToCommand(client, "%t", "AdminCleanupSyntax");
		return Plugin_Handled;
	}
	char requested[64];
	GetCmdArg(1, requested, sizeof(requested));
	int count = CleanupAiSpecialInfected(requested);
	if (StrEqual(requested, "all", false))
	{
		if (client > 0) PrintToChatAll("%t", "AdminCleanupAll", client, count);
		else PrintToServer("%t", "AdminCleanupAllConsole", count);
	}
	else if (count > 0)
	{
		if (client > 0) PrintToChatAll("%t", "AdminCleanupSome", client, count, requested);
		else PrintToServer("%t", "AdminCleanupSomeConsole", count, requested);
	}
	else ReplyToCommand(client, "%t", "AdminCleanupNone", requested);
	return Plugin_Handled;
}

int CleanupAiSpecialInfected(const char[] query)
{
	int count;
	for (int target = 1; target <= MaxClients; target++)
	{
		if (!IsClientInGame(target) || !IsFakeClient(target) || GetClientTeam(target) != TEAM_INFECTED) continue;
		if (!StrEqual(query, "all", false) && !MatchesInfectedName(target, query)) continue;
		ForcePlayerSuicide(target);
		count++;
	}
	return count;
}

bool MatchesInfectedName(int client, const char[] query)
{
	char name[64];
	GetClientName(client, name, sizeof(name));
	return StrContains(name, query, false) >= 0;
}
