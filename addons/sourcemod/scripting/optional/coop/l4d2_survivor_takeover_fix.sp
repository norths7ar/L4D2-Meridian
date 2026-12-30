#pragma semicolon 1
#pragma newdecls required

#include <sourcemod>
#include <dhooks>

/*
	Survivor handoff from Sir's l4d2_takeover_state_fix in Competitive Rework (a42fa124).
	When a survivor switches between a player and a bot, the game respawns the survivor taking over and drops its
	godframes, stagger, get-up and shove fatigue. Carry those states across the handoff.
*/

#define GAMEDATA "l4d2_takeover_state_fix"

/*
	The anim state's event block: the get-up flags from m_bCharged (+0x158) up to and
	including the stagger direction index (+0x17c), 40 bytes, copied as 10 ints.
*/
#define ANIMSTATE_BLOCK_INTS 10

#define MAX_FIELDS 16
#define MAX_STATE_INTS 48

// A run of 4-byte values handed from the replaced survivor to the one taking over.
enum struct Field
{
	bool bAnimState;	// offset into CTerrorPlayerAnimState instead of the player
	int iOffset;
	int iInts;
	bool bAnimation;
}

Field
	g_eFields[MAX_FIELDS];

int
	g_iFields,
	g_iStateInts,
	g_iEventBlock,
	g_iOff_m_PlayerAnimState,
	g_iState[MAXPLAYERS + 1][MAX_STATE_INTS];

float g_fSavedAt[MAXPLAYERS + 1];

public Plugin myinfo =
{
	name = "[L4D2] Survivor Takeover Fix",
	author = "Sir",
	description = "Carries over staggers, animations, godframes and shove fatigue on survivor bot/player takeover.",
	version = "1.0",
	url = "https://github.com/SirPlease/L4D2-Competitive-Rework"
};

public void OnPluginStart()
{
	GameData hGameData = new GameData(GAMEDATA);
	if (hGameData == null)
		SetFailState("Failed to load \"%s.txt\" gamedata.", GAMEDATA);

	g_iOff_m_PlayerAnimState = GetOffsetOrFail(hGameData, "CTerrorPlayer::m_PlayerAnimState");

	AddField(false, GetOffsetOrFail(hGameData, "CTerrorPlayer::m_invulnerabilityTimer") + 4, 2);
	AddField(false, FindPropOrFail("m_staggerTimer") + 4, 2);
	AddField(false, FindPropOrFail("m_staggerStart"), 3);
	AddField(false, FindPropOrFail("m_staggerDir"), 3);
	AddField(false, FindPropOrFail("m_staggerDist"), 1);
	AddField(false, FindPropOrFail("m_knockdownReason"), 1);
	AddField(false, FindPropOrFail("m_knockdownTimer") + 4, 1);
	AddField(false, FindPropOrFail("m_iShovePenalty"), 1);
	AddField(false, FindPropOrFail("m_flNextShoveTime"), 1);

	g_iEventBlock = g_iStateInts;
	int iOff_m_bCharged = GetOffsetOrFail(hGameData, "CTerrorPlayerAnimState::m_bCharged");
	AddField(true, iOff_m_bCharged, ANIMSTATE_BLOCK_INTS);

	/*
		Continue the get-up/stagger from its exact sequence and frame.
		Its root motion is rotated by the eye yaw, which stays locked until the get-up ends.
		Without it the survivor slides the wrong way.
	*/
	AddField(true, GetOffsetOrFail(hGameData, "CMultiPlayerAnimState::m_eCurrentMainSequenceActivity"), 1, true);
	AddField(true, GetOffsetOrFail(hGameData, "CTerrorPlayerAnimState::m_flMotionCycle"), 4, true);
	AddField(true, GetOffsetOrFail(hGameData, "CMultiPlayerAnimState::m_flEyeYaw"), 4, true);
	AddField(false, FindPropOrFail("m_nSequence"), 1, true);
	AddField(false, FindPropOrFail("m_flCycle"), 1, true);
	AddField(false, FindPropOrFail("m_flPlaybackRate"), 1, true);

	EnableDetourOrFail(hGameData, "SurvivorReplacement::Save", Hook_Pre, SurvivorReplacement_Save_Pre);
	EnableDetourOrFail(hGameData, "SurvivorReplacement::Restore", Hook_Post, SurvivorReplacement_Restore_Post);

	delete hGameData;
}

/*
	Save runs on the survivor being replaced.
	ReplaceWithBot calls it right before a team change, TakeOverBot right before moving the bot to "spectator".
*/
MRESReturn SurvivorReplacement_Save_Pre(Address pThis, DHookParam hParams)
{
	int iSource = hParams.Get(1);
	if (iSource < 1 || iSource > MaxClients || !IsClientInGame(iSource) || !IsPlayerAlive(iSource))
		return MRES_Ignored;

	Address pAnimState = GetAnimState(iSource);
	for (int i = 0, n = 0; i < g_iFields; i++)
	{
		for (int j = 0; j < g_eFields[i].iInts; j++, n++)
		{
			int iOffset = g_eFields[i].iOffset + j * 4;
			g_iState[iSource][n] = g_eFields[i].bAnimState
				? LoadFromAddress(pAnimState + view_as<Address>(iOffset), NumberType_Int32)
				: GetEntData(iSource, iOffset, 4);
		}
	}

	g_fSavedAt[iSource] = GetGameTime();
	return MRES_Ignored;
}

/*
	Restore respawns the survivor taking over, which clears its godframes, stagger, knockdown and shove timers,
	and it never puts back the get-up animation that Save recorded. Hand all of that over here.
*/
MRESReturn SurvivorReplacement_Restore_Post(Address pThis, DHookParam hParams)
{
	int iSource = hParams.Get(1);
	int iTarget = hParams.Get(2);
	if (iSource < 1 || iSource > MaxClients || iTarget < 1 || iTarget > MaxClients)
		return MRES_Ignored;

	// Save and Restore run back to back in the same frame.
	if (g_fSavedAt[iSource] != GetGameTime())
		return MRES_Ignored;

	g_fSavedAt[iSource] = 0.0;

	if (!IsClientInGame(iTarget) || !IsPlayerAlive(iTarget))
		return MRES_Ignored;

	Address pAnimState = GetAnimState(iTarget);
	bool bAnimation = IsAnimBlockActive(g_iState[iSource], g_iEventBlock);
	for (int i = 0, n = 0; i < g_iFields; i++)
	{
		if (g_eFields[i].bAnimation && !bAnimation)
		{
			n += g_eFields[i].iInts;
			continue;
		}

		for (int j = 0; j < g_eFields[i].iInts; j++, n++)
		{
			int iOffset = g_eFields[i].iOffset + j * 4;
			if (g_eFields[i].bAnimState)
				StoreToAddress(pAnimState + view_as<Address>(iOffset), g_iState[iSource][n], NumberType_Int32);
			else
				SetEntData(iTarget, iOffset, g_iState[iSource][n], 4, true);
		}
	}

	return MRES_Ignored;
}

/*
	Cleared state is all flag bytes (+0x158 to +0x16c) off and the four trailing indices at -1.
	ClearAnimationState never resets +0x15e, so a fresh bot can hold garbage there, and the three
	bytes after the last flag are padding, both are masked out.
*/
bool IsAnimBlockActive(const int[] iState, int iStart)
{
	static const int iMask[ANIMSTATE_BLOCK_INTS] = {-1, 0xFF00FFFF, -1, -1, -1, 0xFF, -1, -1, -1, -1};
	static const int iCleared[ANIMSTATE_BLOCK_INTS] = {0, 0, 0, 0, 0, 0, -1, -1, -1, -1};

	for (int i = 0; i < ANIMSTATE_BLOCK_INTS; i++)
	{
		if ((iState[iStart + i] ^ iCleared[i]) & iMask[i])
			return true;
	}

	return false;
}

Address GetAnimState(int client)
{
	Address pAnimState = view_as<Address>(GetEntData(client, g_iOff_m_PlayerAnimState, 4));
	if (pAnimState == Address_Null)
		ThrowError("Invalid pointer to \"CTerrorPlayer::m_PlayerAnimState\" (client %d).", client);

	return pAnimState;
}

void AddField(bool bAnimState, int iOffset, int iInts, bool bAnimation = false)
{
	g_eFields[g_iFields].bAnimState = bAnimState;
	g_eFields[g_iFields].iOffset = iOffset;
	g_eFields[g_iFields].iInts = iInts;
	g_eFields[g_iFields].bAnimation = bAnimation;
	g_iFields++;
	g_iStateInts += iInts;
}

int GetOffsetOrFail(GameData hGameData, const char[] sName)
{
	int iOffset = hGameData.GetOffset(sName);
	if (iOffset == -1)
		SetFailState("Missing offset \"%s\"", sName);

	return iOffset;
}

int FindPropOrFail(const char[] sProp)
{
	int iOffset = FindSendPropInfo("CTerrorPlayer", sProp);
	if (iOffset <= 0)
		SetFailState("Could not find netprop: CTerrorPlayer->%s", sProp);

	return iOffset;
}

void EnableDetourOrFail(GameData hGameData, const char[] sName, HookMode eMode, DHookCallback fnCallback)
{
	DynamicDetour hDetour = DynamicDetour.FromConf(hGameData, sName);
	if (!hDetour || !hDetour.Enable(eMode, fnCallback))
		SetFailState("Failed to detour \"%s\"", sName);

	delete hDetour;
}
