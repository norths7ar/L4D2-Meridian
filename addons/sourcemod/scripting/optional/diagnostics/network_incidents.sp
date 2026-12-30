#pragma semicolon 1
#pragma newdecls required

#include <sourcemod>
#include <sdktools>
#include <meridian>
#include <player_manager>
#undef REQUIRE_EXTENSIONS
#include <custom_fakelag>

native bool IsInPause();

public Plugin myinfo =
{
	name = "Network Incidents",
	author = "Northstar",
	description = "Capture per-client network stalls and server frame gaps during live Coop rounds",
	version = "1.1.0",
	url = MERIDIAN_URL
};

#include "network_incidents/channel.inc"
#include "network_incidents/recording.inc"

#define WARMUP_SECONDS 1.5
#define RECEIVE_LIMIT 0.20
#define ACK_LIMIT 0.30
#define FRAME_LIMIT 0.10
#define FLOW_INTERVAL 0.50

enum
{
	AlertReceive = 1,
	AlertAck = 2,
	AlertFrame = 4,
	AlertLatency = 8,
	AlertLoss = 16
}

enum struct Player
{
	int userid;
	int sequence;
	int ack;
	int received;
	int sent;
	float lastPacket;
	bool gapConfounded;
	float ackSince;
	bool waitingAck;
	float stableSince;
	bool armed;
	int alerts;

	float nextFlow;
	float rtt;
	float normalRtt;
	float loss;
	float choke;
	float fakeLagMs;
	int previousFlowFlags;
	int flowFlags;
}

Player g_player[MAXPLAYERS + 1];
bool g_finished, g_live;
float g_lastFrame, g_framePeak;

public APLRes AskPluginLoad2(Handle myself, bool late, char[] error, int maxlength)
{
	MarkNativeAsOptional("CFakeLag_GetPlayerLatency");
	return APLRes_Success;
}

public void OnPluginStart()
{
	PrepareChannels();
	HookEvent("round_start", RoundBoundary, EventHookMode_PostNoCopy);
	HookEvent("round_end", RoundBoundary, EventHookMode_PostNoCopy);
	HookEvent("map_transition", RoundBoundary, EventHookMode_PostNoCopy);
	CreateTimer(0.1, Poll, _, TIMER_REPEAT);
}

public void OnMapStart()
{
	InitRecording();
	g_finished = false;
}

public void OnMapEnd()
{
	g_finished = true;
	ResetSession("map_end");
	DrainRecording();
}

public void OnPluginEnd()
{
	ResetSession("unload");
	DrainRecording();
}

public void RoundBoundary(Event event, const char[] name, bool dontBroadcast)
{
	g_finished = !StrEqual(name, "round_start");
	ResetSession(name);
}

public void OnPause()
{
	ResetSession("pause");
}

public void OnClientPutInServer(int client)
{
	g_player[client].userid = 0;
}

public void OnClientDisconnect(int client)
{
	g_player[client].userid = 0;
}

void ResetSession(const char[] reason)
{
	g_live = false;
	g_lastFrame = g_framePeak = 0.0;
	for (int i = 1; i <= MaxClients; i++) g_player[i].userid = 0;
	EndRecording(reason);
}

public void OnGameFrame()
{
	if (g_live)
	{
		float now = GetEngineTime();
		if (g_lastFrame > 0.0 && now - g_lastFrame > g_framePeak)
			g_framePeak = now - g_lastFrame;
		g_lastFrame = now;
	}
	WriteBatch(16);
}

public Action Poll(Handle timer)
{
	if (g_finished || IsInPause())
	{
		if (g_live) ResetSession("pause");
		return Plugin_Continue;
	}

	// Warm connections during ready-up, but do not retain or flag those samples.
	bool live = PlayerManager_IsRoundLive();
	if (g_live && !live) ResetSession("round_end");
	float now = GetEngineTime();
	bool anyHuman, alert, newAlert;
	for (int i = 1; i <= MaxClients; i++)
	{
		if (!IsClientInGame(i) || IsFakeClient(i)) continue;
		anyHuman = true;
		if (Observe(i, g_player[i], now, live, newAlert)) alert = true;
	}
	if (!anyHuman && g_live) ResetSession("empty");
	g_live = live && anyHuman;
	if (g_live) UpdateRecording(now, alert, newAlert);
	g_framePeak = 0.0;
	return Plugin_Continue;
}

void ReadFlow(int client, Player player, float now, bool live)
{
	player.nextFlow = now + FLOW_INTERVAL;
	player.rtt = GetClientLatency(client, NetFlow_Outgoing);
	player.loss = GetClientAvgLoss(client, NetFlow_Incoming);
	// Low client FPS alone can produce >80% choke on a 100-tick server.
	// Keep it as context, never as a trigger.
	player.choke = GetClientAvgChoke(client, NetFlow_Incoming);
	player.fakeLagMs = GetFeatureStatus(FeatureType_Native, "CFakeLag_GetPlayerLatency") == FeatureStatus_Available
		? CFakeLag_GetPlayerLatency(client) : 0.0;

	// Averages linger after sign-on. Require sustained degradation, not one
	// delayed sample, and don't learn a latency spike as the new baseline.
	int flags;
	if (player.rtt >= 0.150 && player.rtt - player.normalRtt >= 0.080) flags |= AlertLatency;
	if (player.loss >= 0.03) flags |= AlertLoss;
	if (player.rtt > 0.0 && (player.normalRtt == 0.0 || !(flags & AlertLatency)))
		player.normalRtt = player.normalRtt == 0.0 ? player.rtt : player.normalRtt * 0.95 + player.rtt * 0.05;
	player.flowFlags = flags & player.previousFlowFlags;
	player.previousFlowFlags = live && player.armed && now - player.stableSince >= 6.0 ? flags : 0;
}

// The remote frame describes the latest packet. With multiple arrivals we
// cannot tell whether that frame belongs to the packet that ended the gap.
bool SuspectClientStall(const Sample row)
{
	if (row.received != 1 || row.gap < RECEIVE_LIMIT) return false;
	float delta = FloatAbs(row.remoteFrame - row.gap);
	return delta <= 0.050 && delta <= row.gap * 0.20;
}

bool Observe(int client, Player player, float now, bool live, bool &newAlert)
{
	Channel net;
	if (!net.Read(client))
	{
		player.userid = 0;
		return false;
	}
	int uid = GetClientUserId(client);
	Sample row;
	if (player.userid != uid || net.sequence < player.sequence || net.received < player.received
		|| net.sent < player.sent || net.now < player.lastPacket)
	{
		Player clean;
		player = clean;
		player.userid = uid;
		player.stableSince = now;
		player.ackSince = net.now;
	}
	else
	{
		row.at = now;
		row.userid = uid;
		row.sequenceStep = net.sequence - player.sequence;
		row.received = net.received - player.received;
		row.sent = net.sent - player.sent;
		row.ackStep = net.ack - player.ack;
		row.age = net.age;
		// Include the recovery poll as an upper bound on the ACK stall.
		if (row.sent > 0 && (row.ackStep == 0 || player.waitingAck))
			row.ackIdle = net.now - player.ackSince;
		player.waitingAck = row.sent > 0 && row.ackStep == 0;
		if (!player.waitingAck) player.ackSince = net.now;

		// Forced starts, late joins and reconnects can be in-game before the
		// client has finished loading. Never disarm an established stream on a gap.
		bool flowing = row.received > 0 && row.sent > 0 && row.ackStep > 0 && net.age < RECEIVE_LIMIT;
		if (!player.armed || !live || !g_live)
		{
			if (!flowing || net.now - player.lastPacket >= RECEIVE_LIMIT) player.stableSince = now;
			player.armed = now - player.stableSince >= WARMUP_SECONDS;
		}

		if (now >= player.nextFlow) ReadFlow(client, player, now, live);
		// Both ends of the interval must belong to live play.
		if (live && g_live && player.armed)
		{
			row.serverFrame = g_framePeak;
			net.RemoteFrame(row.remoteFrame, row.remoteJitter);
			row.rtt = player.rtt;
			row.loss = player.loss;
			row.choke = player.choke;
			row.fakeLagMs = player.fakeLagMs;
			row.flags = player.flowFlags;

			// No interval inside this batch can exceed its two endpoints.
			// On recovery age may already be zero, so inspect packet history.
			if (row.received > 0 && net.now - net.age - player.lastPacket >= RECEIVE_LIMIT)
				row.gap = net.RecoveryGap(player.sequence, player.lastPacket);
			if (row.age >= RECEIVE_LIMIT || row.gap >= RECEIVE_LIMIT) row.flags |= AlertReceive;
			if (row.ackIdle >= ACK_LIMIT && (player.waitingAck || row.serverFrame < FRAME_LIMIT))
				row.flags |= AlertAck;
			if (row.serverFrame >= FRAME_LIMIT) row.flags |= AlertFrame;

			// A server hitch or simulated lag may precede the recovery poll.
			if (row.serverFrame >= FRAME_LIMIT || row.fakeLagMs > 0.0)
				player.gapConfounded = true;
			if (row.received > 0)
			{
				row.clientStall = !player.gapConfounded && SuspectClientStall(row);
				player.gapConfounded = false;
			}
			Record(row);
		}
	}

	if (row.flags & ~player.alerts) newAlert = true;
	player.alerts = row.flags;
	player.sequence = net.sequence;
	player.received = net.received;
	player.sent = net.sent;
	player.ack = net.ack;
	player.lastPacket = net.now - net.age;
	return row.flags != 0;
}
