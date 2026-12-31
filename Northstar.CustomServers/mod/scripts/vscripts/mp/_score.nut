untyped

global function Score_Init

global function AddPlayerScore
global function ScoreEvent_PlayerKilled
global function ScoreEvent_TitanDoomed
global function ScoreEvent_TitanKilled
global function ScoreEvent_NPCKilled
global function ScoreEvent_MatchComplete
global function ScoreEvent_RoundComplete

global function ScoreEvent_SetEarnMeterValues
global function ScoreEvent_SetupEarnMeterValuesForMixedModes
global function ScoreEvent_SetupEarnMeterValuesForTitanModes

global function ScoreEvent_GetPlayerMVP
global function ScoreEvent_SetMVPCompareFunc
global function ScoreEvent_PlayerAssist

struct {
	float earn_meter_pilot_multiplier = 1.0
	float earn_meter_titan_multiplier = 1.0
	int earn_meter_pilot_overdrive = ePilotOverdrive.Enabled

	bool firstStrikeDone = false
	IntFromEntityCompare mvpCompareFunc = null
} file

void function Score_Init()
{
	SvXP_Init()
	AddCallback_OnClientConnected( InitPlayerForScoreEvents )

	file.earn_meter_pilot_multiplier = GetCurrentPlaylistVarFloat( "earn_meter_pilot_multiplier", 1.0 )
	file.earn_meter_titan_multiplier = GetCurrentPlaylistVarFloat( "earn_meter_titan_multiplier", 1.0 )
	file.earn_meter_pilot_overdrive = GetCurrentPlaylistVarInt( "earn_meter_pilot_overdrive", ePilotOverdrive.Enabled )
}

void function InitPlayerForScoreEvents( entity player )
{	
	player.s.currentKillstreak <- 0
	player.s.lastKillTime <- 0.0
	player.s.currentTimedKillstreak <- 0
	player.s.lastKillTime_Mayhem <- 0.0
	player.s.currentTimedKillstreak_Mayhem <- 0 
	player.s.lastKillTime_Onslaught <- 0.0
	player.s.currentTimedKillstreak_Onslaught <- 0 
}

void function AddPlayerScore( entity targetPlayer, string scoreEventName, entity associatedEnt = null, var displayTypeOverride = null, int pointValueOverride = -1, float earnMeterPercentage = -1 )
{
	ScoreEvent event = clone GetScoreEvent( scoreEventName )
	
	if ( !event.enabled || !IsValid( targetPlayer ) || !targetPlayer.IsPlayer() )
		return

	var associatedHandle = 0
	if ( associatedEnt != null )
		associatedHandle = associatedEnt.GetEncodedEHandle()
		
	if ( pointValueOverride != -1 )
		event.pointValue = pointValueOverride 
	
	float earnScale = targetPlayer.IsTitan() ? 0.0 : 1.0
	float ownScale = targetPlayer.IsTitan() ? event.coreMeterScalar : 1.0
	
	float earnValue = event.earnMeterEarnValue * earnScale
	float ownValue = event.earnMeterOwnValue * ownScale

	if ( earnMeterPercentage != -1 )
	{
		earnValue *= earnMeterPercentage
		ownValue *= earnMeterPercentage
	}
	
	PlayerEarnMeter_AddEarnedAndOwned( targetPlayer, earnValue, ownValue )
	
	// PlayerEarnMeter_AddEarnedAndOwned handles this scaling by itself, we just need to do this for the visual stuff
	if ( targetPlayer.IsTitan() )
	{
		ownValue *= file.earn_meter_titan_multiplier
	}
	else
	{
		earnValue *= file.earn_meter_pilot_multiplier
		ownValue *= file.earn_meter_pilot_multiplier
		if ( !PlayerEarnMeter_CanEarn( targetPlayer ) )
		{
			earnValue = 0.0
			ownValue = 0.0
		}
		else if ( file.earn_meter_pilot_overdrive == ePilotOverdrive.Only )
			ownValue = 0.0
		else if ( file.earn_meter_pilot_overdrive == ePilotOverdrive.Disabled )
			earnValue = 0.0
	}

	if ( displayTypeOverride != null && displayTypeOverride != "" )
	{
		if ( typeof( displayTypeOverride ) == "int" )
			event.displayType = expect int( displayTypeOverride )
		else
			event.displayType = int( displayTypeOverride )
	}
	
	Remote_CallFunction_NonReplay( targetPlayer, "ServerCallback_ScoreEvent", event.eventId, event.pointValue, event.displayType, associatedHandle, ownValue, earnValue )
	
	if ( event.displayType & eEventDisplayType.CALLINGCARD ) // callingcardevents are shown to all players
	{
		foreach ( entity player in GetPlayerArray() )
		{
			if ( player == targetPlayer ) // targetplayer already gets this in the scorevent callback
				continue
				
			Remote_CallFunction_NonReplay( player, "ServerCallback_CallingCardEvent", event.eventId, associatedHandle )
		}
	}
	
	if ( ScoreEvent_HasConversation( event ) )
		PlayFactionDialogueToPlayer( event.conversation, targetPlayer )
		
	HandleXPGainForScoreEvent( targetPlayer, event )

	switch ( scoreEventName )
	{
		case "FlagCapture":
			UpdatePlayerStat( targetPlayer, "misc_stats", "flagsCaptured" )
			break
		case "FlagReturn":
			UpdatePlayerStat( targetPlayer, "misc_stats", "flagsReturned" )
			break
		case "ControlPointCapture":
			UpdatePlayerStat( targetPlayer, "misc_stats", "hardpointsCaptured" )
			break
	}
}

void function ScoreEvent_PlayerKilled( entity victim, entity attacker, var damageInfo )
{
	// reset killstreaks and stuff		
	victim.s.currentKillstreak = 0
	victim.s.lastKillTime = 0.0
	victim.s.currentTimedKillstreak = 0
	victim.s.lastKillTime_Mayhem = 0.0
	victim.s.currentTimedKillstreak_Mayhem = 0
	victim.s.lastKillTime_Onslaught = 0.0
	victim.s.currentTimedKillstreak_Onslaught = 0
	
	victim.p.numberOfDeathsSinceLastKill++ // this is reset on kill
	victim.p.lastDeathTime = Time()
	victim.p.lastKiller = attacker
	victim.p.seekingRevenge = true
	
	// have to do this early before we reset victim's player killstreaks
	// nemesis when you kill a player that is dominating you
	if ( attacker.IsPlayer() && attacker in victim.p.playerKillStreaks && victim.p.playerKillStreaks[ attacker ] >= NEMESIS_KILL_REQUIREMENT )
		AddPlayerScore( attacker, "Nemesis", attacker )
	
	// reset killstreaks on specific players
	foreach ( entity killstreakPlayer, int numKills in victim.p.playerKillStreaks )
		delete victim.p.playerKillStreaks[ killstreakPlayer ]

	if ( victim.IsTitan() )
		ScoreEvent_TitanKilled( victim, attacker, damageInfo )

	if ( !attacker.IsPlayer() )
		return

	// pilot kill
	string pilotKillEvent = "KillPilot"
	if ( IsPilotEliminationBased() )
		pilotKillEvent = "EliminatePilot"

	AddPlayerScore( attacker, pilotKillEvent, victim )

	// mvp kill
	bool enoughPlayerForMVP = GetPlayerArrayOfTeam( victim.GetTeam() ).len() > 1
	if ( IsFFAGame() )
		enoughPlayerForMVP = GetPlayerArray().len() > 2
	if ( enoughPlayerForMVP && ScoreEvent_GetPlayerMVP( victim.GetTeam() ) == victim )
		AddPlayerScore( attacker, "KilledMVP", victim )
	
	// headshot
	if ( DamageInfo_GetCustomDamageType( damageInfo ) & DF_HEADSHOT )
		AddPlayerScore( attacker, "Headshot", victim )
	
	// first strike
	if ( !file.firstStrikeDone )
	{
		file.firstStrikeDone = true
		AddPlayerScore( attacker, "FirstStrike", attacker )
	}
	
	// comeback
	if ( attacker.p.numberOfDeathsSinceLastKill >= COMEBACK_DEATHS_REQUIREMENT )
		AddPlayerScore( attacker, "Comeback" )
	attacker.p.numberOfDeathsSinceLastKill = 0 // since they got a kill, reset the comeback counter
	
	// revenge + quick revenge
	if ( attacker.p.lastKiller == victim && attacker.p.seekingRevenge )
	{
		if ( Time() <= attacker.p.lastDeathTime + QUICK_REVENGE_TIME_LIMIT )
			AddPlayerScore( attacker, "QuickRevenge", victim )
		else
			AddPlayerScore( attacker, "Revenge", victim )
		attacker.p.seekingRevenge = false
	}
	
	// untimed killstreaks
	attacker.s.currentKillstreak++
	if ( attacker.s.currentKillstreak == KILLINGSPREE_KILL_REQUIREMENT )
		AddPlayerScore( attacker, "KillingSpree", attacker )
	else if ( attacker.s.currentKillstreak == RAMPAGE_KILL_REQUIREMENT )
		AddPlayerScore( attacker, "Rampage", attacker )
	
	// increment untimed killstreaks against specific players
	if ( !( victim in attacker.p.playerKillStreaks ) )
		attacker.p.playerKillStreaks[ victim ] <- 1
	else
		attacker.p.playerKillStreaks[ victim ]++
	
	// dominating
	if ( attacker.p.playerKillStreaks[ victim ] >= DOMINATING_KILL_REQUIREMENT )
		AddPlayerScore( attacker, "Dominating", victim )
	
	if ( Time() - attacker.s.lastKillTime > CASCADINGKILL_REQUIREMENT_TIME )
	{
		attacker.s.currentTimedKillstreak = 0 // reset first before kill
		attacker.s.lastKillTime = Time()
	}
	
	// timed killstreaks
	if ( Time() - attacker.s.lastKillTime <= CASCADINGKILL_REQUIREMENT_TIME )
	{
		attacker.s.currentTimedKillstreak++
		
		if ( attacker.s.currentTimedKillstreak == DOUBLEKILL_REQUIREMENT_KILLS )
			AddPlayerScore( attacker, "DoubleKill", attacker )
		else if ( attacker.s.currentTimedKillstreak == TRIPLEKILL_REQUIREMENT_KILLS )
			AddPlayerScore( attacker, "TripleKill", attacker )
		else if ( attacker.s.currentTimedKillstreak >= MEGAKILL_REQUIREMENT_KILLS )
			AddPlayerScore( attacker, "MegaKill", attacker )
	}
	
	attacker.s.lastKillTime = Time()
}

void function ScoreEvent_TitanDoomed( entity titan, entity attacker, var damageInfo )
{
	// will this handle npc titans with no owners well? i have literally no idea
	
	if ( titan.IsNPC() )
		AddPlayerScore( attacker, "DoomAutoTitan", titan )
	else
		AddPlayerScore( attacker, "DoomTitan", titan )
}

void function ScoreEvent_TitanKilled( entity victim, entity attacker, var damageInfo )
{
	// titan damage history is stored on titanSoul, except when killed by termination where it is on victim
	bool killedByTermination = DamageInfo_GetDamageSourceIdentifier( damageInfo ) == eDamageSourceId.titan_execution
	entity damageHistorySaver = killedByTermination ? victim : victim.GetTitanSoul()
	if ( IsValid( damageHistorySaver ) )
		ScoreEvent_PlayerAssist( damageHistorySaver, attacker, "TitanAssist" )

	// will this handle npc titans with no owners well? i have literally no idea
	if ( !IsValid( attacker ) || !attacker.IsPlayer() )
		return

	string scoreEvent = "KillTitan"
	if ( attacker.IsTitan() )
		scoreEvent = "TitanKillTitan"

	if ( IsTitanEliminationBased() )
		scoreEvent = "EliminateTitan"

	bool isPlayerTitan = IsValid( victim.GetBossPlayer() ) || victim.IsPlayer()
	if ( isPlayerTitan ) // to confirm this is a pet titan or player titan
		AddPlayerScore( attacker, scoreEvent, attacker ) // this will show the "Titan Kill" callsign event
	else
		AddPlayerScore( attacker, scoreEvent )

	if( !victim.IsNPC() ) // don't let killing a npc titan plays dialogue
		KilledPlayerTitanDialogue( attacker, victim )
}

void function ScoreEvent_NPCKilled( entity victim, entity attacker, var damageInfo )
{
	try
	{		
		// have to trycatch this because marvins will crash on kill if we dont
		AddPlayerScore( attacker, ScoreEventForNPCKilled( victim, damageInfo ), victim )
	}
	catch ( ex ) {}

	if ( !IsValid( attacker ) || !attacker.IsPlayer() )
		return

	// headshot on NPCs (0 earn meter)
	if ( DamageInfo_GetCustomDamageType( damageInfo ) & DF_HEADSHOT )
		AddPlayerScore( attacker, "Headshot", victim, null, -1, 0.0 )

	// mayhem/onslaught (timed killstreaks vs human-sized AI)
	if ( !IsHumanSized( victim ) )
		return

	// reset before checking
	if ( Time() - attacker.s.lastKillTime_Mayhem > MAYHEM_REQUIREMENT_TIME )
	{
		attacker.s.currentTimedKillstreak_Mayhem = 0
		attacker.s.lastKillTime_Mayhem = Time()
	}
	if ( Time() - attacker.s.lastKillTime_Mayhem <= MAYHEM_REQUIREMENT_TIME )
	{
		attacker.s.currentTimedKillstreak_Mayhem++
		
		if ( attacker.s.currentTimedKillstreak_Mayhem == MAYHEM_REQUIREMENT_KILLS )
			AddPlayerScore( attacker, "Mayhem" )
	}

	// reset before checking
	if ( Time() - attacker.s.lastKillTime_Onslaught > ONSLAUGHT_REQUIREMENT_TIME )
	{
		attacker.s.currentTimedKillstreak_Onslaught = 0
		attacker.s.lastKillTime_Onslaught = Time()
	}
	if ( Time() - attacker.s.lastKillTime_Onslaught <= ONSLAUGHT_REQUIREMENT_TIME )
	{
		attacker.s.currentTimedKillstreak_Onslaught++
		
		if ( attacker.s.currentTimedKillstreak_Onslaught == ONSLAUGHT_REQUIREMENT_KILLS )
			AddPlayerScore( attacker, "Onslaught" )
	}
}

void function ScoreEvent_MatchComplete( int winningTeam )
{
	foreach( entity player in GetPlayerArray() )
	{
		AddPlayerScore( player, "MatchComplete" )
		SetPlayerChallengeMatchComplete( player )
		if ( player.GetTeam() == winningTeam )
		{
			AddPlayerScore( player, "MatchVictory" )
			SetPlayerChallengeMatchWon( player, true )
		}
		else
			SetPlayerChallengeMatchWon( player, false )
	}
}

void function ScoreEvent_RoundComplete( int winningTeam )
{
	foreach( entity player in GetPlayerArray() )
	{
		AddPlayerScore( player, "RoundComplete" )
		if ( player.GetTeam() == winningTeam )
			AddPlayerScore( player, "RoundVictory" )
	}
}

void function ScoreEvent_SetEarnMeterValues( string eventName, float earned, float owned, float coreScale = 1.0 )
{
	ScoreEvent event = GetScoreEvent( eventName )
	event.earnMeterEarnValue = earned
	event.earnMeterOwnValue = owned
	event.coreMeterScalar = coreScale
}

void function ScoreEvent_SetupEarnMeterValuesForMixedModes() // mixed modes in this case means modes with both pilots and titans
{
	if ( IsLobby() )
		return

	// todo needs earn/overdrive values
	// player-controlled stuff
	ScoreEvent_SetEarnMeterValues( "KillPilot", 0.07, 0.15, 0.33 ) // 5% for titan cores
	ScoreEvent_SetEarnMeterValues( "EliminatePilot", 0.07, 0.15, 0.33 )
	ScoreEvent_SetEarnMeterValues( "KillTitan", 0.0, 0.15 )
	ScoreEvent_SetEarnMeterValues( "EliminateTitan", 0.0, 0.15 )
	ScoreEvent_SetEarnMeterValues( "TitanKillTitan", 0.0, 0.0 ) // unsure
	ScoreEvent_SetEarnMeterValues( "PilotBatteryStolen", 0.0, 0.35 ) // this actually just doesn't have overdrive in vanilla even
	ScoreEvent_SetEarnMeterValues( "Headshot", 0.0, 0.02 )
	ScoreEvent_SetEarnMeterValues( "FirstStrike", 0.0, 0.05 )
	ScoreEvent_SetEarnMeterValues( "Execution", 0.0, 0.1 )
	ScoreEvent_SetEarnMeterValues( "PilotBatteryApplied", 0.0, 0.35 )
	
	// ai
	ScoreEvent_SetEarnMeterValues( "KillGrunt", 0.02, 0.02, 0.5 )
	ScoreEvent_SetEarnMeterValues( "KillSpectre", 0.02, 0.02, 0.5 )
	ScoreEvent_SetEarnMeterValues( "LeechSpectre", 0.02, 0.02 )
	ScoreEvent_SetEarnMeterValues( "KillStalker", 0.02, 0.02, 0.5 )
	ScoreEvent_SetEarnMeterValues( "KillSuperSpectre", 0.0, 0.1, 0.5 )
}

void function ScoreEvent_SetupEarnMeterValuesForTitanModes()
{
	// relatively sure we don't have to do anything here but leaving this function for consistency
}

entity function ScoreEvent_GetPlayerMVP( int team = 0 )
{
	if ( IsFFAGame() )
		team = 0

	array<entity> sortedPlayer
	if ( file.mvpCompareFunc != null )
		sortedPlayer = GetSortedPlayers( file.mvpCompareFunc, team )
	else
		sortedPlayer = GetSortedPlayers( GameMode_GetScoreCompareFunc( GAMETYPE ), team )

	if ( sortedPlayer.len() == 0 )
		return null

	return sortedPlayer[ 0 ]
}

void function ScoreEvent_SetMVPCompareFunc( IntFromEntityCompare func )
{
	file.mvpCompareFunc = func
}

void function ScoreEvent_PlayerAssist( entity victim, entity attacker, string eventName, var displayTypeOverride = null )
{
	if ( !IsValid( victim ) || victim.IsMarkedForDeletion() )
		return

	table<int, bool> alreadyAssisted
	foreach ( DamageHistoryStruct attackerInfo in victim.e.recentDamageHistory )
	{
		if ( !IsValid( attackerInfo.attacker ) || !attackerInfo.attacker.IsPlayer() )
			continue

		if ( attackerInfo.attacker == victim )
			continue

		if ( attackerInfo.attacker == victim.GetOwner() || attackerInfo.attacker == victim.GetBossPlayer() )
			continue

		if ( IsSoul( victim ) && attackerInfo.attacker == victim.GetTitan() )
			continue

		int eHandle = attackerInfo.attacker.GetEncodedEHandle()
		bool exists = eHandle in alreadyAssisted
		if ( attackerInfo.attacker != attacker && !exists )
		{
			alreadyAssisted[ eHandle ] <- true
			int killerHandle = ( IsValid( attacker ) && !attacker.IsProjectile() ) ? attacker.GetEncodedEHandle() : victim.GetEncodedEHandle()
			Remote_CallFunction_NonReplay( attackerInfo.attacker, "ServerCallback_SetAssistInformation", attackerInfo.damageSourceId, killerHandle, victim.GetEncodedEHandle(), attackerInfo.time )
			AddPlayerScore( attackerInfo.attacker, eventName, victim, displayTypeOverride )
			attackerInfo.attacker.AddToPlayerGameStat( PGS_ASSISTS, 1 )
		}
	}
}

// faction dialogue
void function KilledPlayerTitanDialogue( entity attacker, entity victim )
{
	if( !attacker.IsPlayer() )
		return
	entity titan
	if ( victim.IsTitan() )
		titan = victim

	if( !IsValid( titan ) )
		return
	string titanCharacterName = GetTitanCharacterName( titan )

	switch( titanCharacterName )
	{
		case "ion":
			PlayFactionDialogueToPlayer( "kc_pilotkillIon", attacker )
			return
		case "tone":
			PlayFactionDialogueToPlayer( "kc_pilotkillTone", attacker )
			return
		case "legion":
			PlayFactionDialogueToPlayer( "kc_pilotkillLegion", attacker )
			return
		case "scorch":
			PlayFactionDialogueToPlayer( "kc_pilotkillScorch", attacker )
			return
		case "ronin":
			PlayFactionDialogueToPlayer( "kc_pilotkillRonin", attacker )
			return
		case "northstar":
			PlayFactionDialogueToPlayer( "kc_pilotkillNorthstar", attacker )
			return
		default:
			PlayFactionDialogueToPlayer( "kc_pilotkilltitan", attacker )
			return
	}
}
