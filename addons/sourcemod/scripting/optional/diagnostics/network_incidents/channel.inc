// Keep SDKCall handles, never a client's netchannel pointer. The engine owns
// the channel and can replace it during sign-on or a level transition.
static Handle s_playerNetInfo, s_bufferSize, s_time, s_age, s_total;
static Handle s_sequences, s_valid, s_packetTime, s_remoteFrame;

void PrepareChannels()
{
	GameData data = new GameData("network_incidents");
	if (data == null) SetFailState("Missing network_incidents gamedata");

	s_playerNetInfo = PrepareQuery(data, "GetPlayerNetInfo", SDKType_PlainOldData, 1, SDKCall_Engine);
	s_bufferSize = PrepareQuery(data, "GetBufferSize", SDKType_PlainOldData);
	s_time = PrepareQuery(data, "GetTime", SDKType_Float);
	s_age = PrepareQuery(data, "GetTimeSinceLastReceived", SDKType_Float);
	s_total = PrepareQuery(data, "GetTotalPackets", SDKType_PlainOldData, 1);
	s_valid = PrepareQuery(data, "IsValidPacket", SDKType_Bool, 2);
	s_packetTime = PrepareQuery(data, "GetPacketTime", SDKType_Float, 2);
	s_sequences = PrepareOutputs(data, "GetSequenceData", SDKType_PlainOldData, 3);
	s_remoteFrame = PrepareOutputs(data, "GetRemoteFramerate", SDKType_Float, 2);
	delete data;
}

static void StartQuery(GameData data, const char[] name, SDKCallType owner)
{
	StartPrepSDKCall(owner);
	if (!PrepSDKCall_SetFromConf(data, SDKConf_Signature, name))
		SetFailState("Cannot resolve engine method %s (requires L4D2 Linux)", name);
}

static Handle FinishQuery(const char[] name)
{
	Handle call = EndPrepSDKCall();
	if (call == null) SetFailState("Cannot prepare SDKCall for %s", name);
	return call;
}

static Handle PrepareQuery(GameData data, const char[] name, SDKType result, int args = 0, SDKCallType owner = SDKCall_Raw)
{
	StartQuery(data, name, owner);
	PrepSDKCall_SetReturnInfo(result, SDKPass_Plain);
	for (int i; i < args; i++) PrepSDKCall_AddParameter(SDKType_PlainOldData, SDKPass_Plain);
	return FinishQuery(name);
}

static Handle PrepareOutputs(GameData data, const char[] name, SDKType type, int count)
{
	StartQuery(data, name, SDKCall_Raw);
	for (int i; i < count; i++)
		PrepSDKCall_AddParameter(type, SDKPass_ByRef, 0, VENCODE_FLAG_COPYBACK);
	return FinishQuery(name);
}

enum struct Channel
{
	Address ptr;
	float now;
	float age;
	int sequence;
	int ack;
	int received;
	int sent;

	bool Read(int client)
	{
		this.ptr = SDKCall(s_playerNetInfo, client);
		if (this.ptr == Address_Null) return false;
		this.now = SDKCall(s_time, this.ptr);
		this.age = SDKCall(s_age, this.ptr);
		int outgoing;
		SDKCall(s_sequences, this.ptr, outgoing, this.sequence, this.ack);
		this.received = SDKCall(s_total, this.ptr, NetFlow_Incoming);
		this.sent = SDKCall(s_total, this.ptr, NetFlow_Outgoing);
		return true;
	}

	void RemoteFrame(float &mean, float &deviation)
	{
		SDKCall(s_remoteFrame, this.ptr, mean, deviation);
	}

	// Missing/choked slots also have timestamps. Only valid slots bound a gap.
	// A sequence jump beyond the ring cannot be reconstructed reliably.
	float RecoveryGap(int previous, float lastTime)
	{
		int capacity = SDKCall(s_bufferSize, this.ptr);
		if (capacity <= 0 || capacity > 1024 || this.sequence - previous > capacity) return -1.0;

		float peak;
		for (int seq = previous + 1; seq <= this.sequence; seq++)
		{
			if (!SDKCall(s_valid, this.ptr, NetFlow_Incoming, seq)) continue;
			float stamp = SDKCall(s_packetTime, this.ptr, NetFlow_Incoming, seq);
			if (stamp - lastTime > peak) peak = stamp - lastTime;
			lastTime = stamp;
		}
		return peak;
	}
}
