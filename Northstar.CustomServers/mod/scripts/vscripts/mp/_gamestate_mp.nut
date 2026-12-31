untyped

global function PIN_GameStart
global function SetGameState
global function GameState_EntitiesDidLoad
global function WaittillGameStateOrHigher
global function AddCallback_OnRoundEndCleanup

global function SetShouldUsePickLoadoutScreen
global function SetShouldSpectateInPickLoadoutScreen
global function SetSwitchSidesBased
global function SetSuddenDeathBased
global function SetTimerBased
global function SetShouldUseRoundWinningKillReplay
global function SetRoundWinningKillReplayKillClasses
global function SetRoundWinningKillReplayAttacker
global function SetCallback_TryUseProjectileReplay
global function ShouldTryUseProjectileReplay
global function SetWinner
global function SetTimeoutWinnerDecisionFunc
global function AddTeamScore
global function AddTeamRoundScoreNoStateChange
global function GetWinningTeamWithFFASupport

global function GameState_GetTimeLimitOverride
global function GameState_IsTimerBased
global function GameState_IsSwitchSidesBased
global function GameState_HasSwitchedSides
global function IsRoundBasedGameOver
global function SpectatePlayerDuringPickLoadout
global function ShouldRunEvac
global function GiveTitanToPlayer
global function GetTimeLimit_ForGameMode

struct {
	// used for togglable parts of gamestate
	bool usePickLoadoutScreen
	bool spectateInPickLoadoutScreen = false
	bool switchSidesBased
	bool suddenDeathBased
	bool timerBased = true
	int functionref() timeoutWinnerDecisionFunc

	// for waitingforplayers
	int numPlayersFullyConnected

	bool hasSwitchedSides
	bool enteredSuddenDeath = false

	int announceRoundWinnerWinningSubstr
	int announceRoundWinnerLosingSubstr

	bool roundWinningKillReplayTrackPilotKills = true
	bool roundWinningKillReplayTrackTitanKills = false

	bool gameWonThisFrame
	bool hasKillForGameWonThisFrame
	float roundWinningKillReplayTime
	entity roundWinningKillReplayVictim
	entity roundWinningKillReplayAttacker
	int roundWinningKillReplayInflictorEHandle // this is either the inflictor or the attacker
	int roundWinningKillReplayMethodOfDeath
	float roundWinningKillReplayTimeOfDeath
	float roundWinningKillReplayHealthFrac

	array<void functionref()> roundEndCleanupCallbacks
	bool functionref( entity victim, entity attacker, var damageInfo, bool isRoundEnd ) shouldTryUseProjectileReplayCallback
} file









/*
 ██████   █████  ███    ███ ███████ ███████ ████████  █████  ████████ ███████ ███████
██       ██   ██ ████  ████ ██      ██         ██    ██   ██    ██    ██      ██
██   ███ ███████ ██ ████ ██ █████   ███████    ██    ███████    ██    █████   ███████
██    ██ ██   ██ ██  ██  ██ ██           ██    ██    ██   ██    ██    ██           ██
 ██████  ██   ██ ██      ██ ███████ ███████    ██    ██   ██    ██    ███████ ███████
*/

void function PIN_GameStart()
{
	// todo: using the pin telemetry function here, weird and was done veeery early on before i knew how this all worked, should use a different one

	// called from InitGameState
	//FlagInit( "ReadyToStartMatch" )

	SetServerVar( "winningTeam", -1 )

	AddCallback_GameStateEnter( eGameState.WaitingForCustomStart, GameStateEnter_WaitingForCustomStart )
	AddCallback_GameStateEnter( eGameState.WaitingForPlayers, GameStateEnter_WaitingForPlayers )
	AddCallback_OnClientConnected( WaitingForPlayers_ClientConnected )

	AddCallback_GameStateEnter( eGameState.PickLoadout, GameStateEnter_PickLoadout )
	AddCallback_GameStateEnter( eGameState.Prematch, GameStateEnter_Prematch )
	AddCallback_GameStateEnter( eGameState.Playing, GameStateEnter_Playing )
	AddCallback_GameStateEnter( eGameState.WinnerDetermined, GameStateEnter_WinnerDetermined )
	AddCallback_GameStateEnter( eGameState.SwitchingSides, GameStateEnter_SwitchingSides )
	AddCallback_GameStateEnter( eGameState.SuddenDeath, GameStateEnter_SuddenDeath )
	AddCallback_GameStateEnter( eGameState.Postmatch, GameStateEnter_Postmatch )

	AddCallback_OnPlayerKilled( OnPlayerKilled )
	AddDeathCallback( "npc_titan", OnTitanKilled )
	AddCallback_EntityChangedTeam( "player", OnPlayerChangedTeam )

	RegisterSignal( "CleanUpEntitiesForRoundEnd" )
}

void function GameState_EntitiesDidLoad()
{
	if ( GetClassicMPMode() || ClassicMP_ShouldTryIntroAndEpilogueWithoutClassicMP() )
		ClassicMP_SetupIntro()
}

void function WaittillGameStateOrHigher( int gameState )
{
	while ( GetGameState() < gameState )
		svGlobal.levelEnt.WaitSignal( "GameStateChanged" )
}

bool function ShouldTryUseProjectileReplay( entity victim, entity attacker, var damageInfo, bool isRoundEnd )
{
	if ( file.shouldTryUseProjectileReplayCallback != null )
		return file.shouldTryUseProjectileReplayCallback( victim, attacker, damageInfo, isRoundEnd )
	// default to true (vanilla behaviour)
	return true
}

/// This is to move all NPCs that a player owns from one team to the other during a match
/// Auto-Titans, Turrets, Ticks and Hacked Spectres will all move along together with the player to the new Team
/// Also possibly prevents mods that spawns other types of NPCs that players can own from breaking when switching (i.e Drones, Hacked Reapers)
void function OnPlayerChangedTeam( entity player )
{
	if ( !player.hasConnected ) // Prevents players who just joined to trigger below code, as server always pre setups their teams
		return

	if( IsIMCOrMilitiaTeam( player.GetTeam() ) )
		NotifyClientsOfTeamChange( player, GetOtherTeam( player.GetTeam() ), player.GetTeam() )

	foreach( npc in GetNPCArray() )
	{
		entity bossPlayer = npc.GetBossPlayer()
		if ( IsValidPlayer( bossPlayer ) && bossPlayer == player && IsAlive( npc ) )
			SetTeam( npc, player.GetTeam() )
	}
}









/*
 ██████   █████  ███    ███ ███████     ███████ ███████ ████████ ██    ██ ██████
██       ██   ██ ████  ████ ██          ██      ██         ██    ██    ██ ██   ██
██   ███ ███████ ██ ████ ██ █████       ███████ █████      ██    ██    ██ ██████
██    ██ ██   ██ ██  ██  ██ ██               ██ ██         ██    ██    ██ ██
 ██████  ██   ██ ██      ██ ███████     ███████ ███████    ██     ██████  ██
*/

void function SetGameState( int newState )
{
	if ( newState == GetGameState() )
		return

	SetServerVar( "gameStateChangeTime", Time() )
	SetServerVar( "gameState", newState )
	svGlobal.levelEnt.Signal( "GameStateChanged" )

	// added in AddCallback_GameStateEnter
	foreach ( callbackFunc in svGlobal.gameStateEnterCallbacks[ newState ] )
		callbackFunc()
}

void function AddTeamScore( int team, int amount )
{
	if ( !GamePlayingOrSuddenDeath() )
		return

	int scoreLimit
	if ( IsRoundBased() )
		scoreLimit = GameMode_GetRoundScoreLimit( GAMETYPE )
	else
		scoreLimit = GameMode_GetScoreLimit( GAMETYPE )

	int maxScoreLimit = scoreLimit
	if ( file.switchSidesBased && !file.hasSwitchedSides )
		scoreLimit = ( scoreLimit + 1 ) / 2

	int score = GameRules_GetTeamScore( team )
	int newScore = score + amount
	if ( !GameScore_AllowPointsOverLimit() && amount > 0 && newScore > scoreLimit )
		newScore = score < scoreLimit ? scoreLimit : score
	int fixedAmount = newScore - score

	GameRules_SetTeamScore( team, score + fixedAmount )
	GameRules_SetTeamScore2( team, GameRules_GetTeamScore2( team ) + fixedAmount )

	score = GameRules_GetTeamScore( team )
	if ( score >= scoreLimit || GetGameState() == eGameState.SuddenDeath )
	{
		if ( file.switchSidesBased && !file.hasSwitchedSides && maxScoreLimit != scoreLimit && score < maxScoreLimit )
			SetGameState( eGameState.SwitchingSides )
		else
			SetWinner( team )
	}
}

void function AddTeamRoundScoreNoStateChange( int team, int amount = 1 )
{
	int scoreLimit = GameMode_GetScoreLimit( GAMETYPE )
	int score = GameRules_GetTeamScore( team )

	if ( IsRoundBased() )
	{
		scoreLimit = GameMode_GetRoundScoreLimit( GAMETYPE )
		score = GameRules_GetTeamScore2( team )
	}

	int newScore = score + amount
	if ( newScore > scoreLimit && !GameScore_AllowPointsOverLimit() )
		newScore = scoreLimit

	GameRules_SetTeamScore( team, newScore )
	GameRules_SetTeamScore2( team, newScore )
}

void function SetWinner( int team, string winningReason = "", string losingReason = "" )
{
	SetServerVar( "winningTeam", team )

	file.gameWonThisFrame = true
	thread UpdateGameWonThisFrameNextFrame()

	if ( winningReason.len() == 0 )
		file.announceRoundWinnerWinningSubstr = 0
	else
		file.announceRoundWinnerWinningSubstr = GetStringID( winningReason )

	if ( losingReason.len() == 0 )
		file.announceRoundWinnerLosingSubstr = 0
	else
		file.announceRoundWinnerLosingSubstr = GetStringID( losingReason )

	if ( GamePlayingOrSuddenDeath() )
	{
		if ( IsRoundBased() )
		{
			if ( team != TEAM_UNASSIGNED )
			{
				GameRules_SetTeamScore( team, GameRules_GetTeamScore( team ) + 1 )
				GameRules_SetTeamScore2( team, GameRules_GetTeamScore2( team ) + 1 )
			}

			SetGameState( eGameState.WinnerDetermined )
			ScoreEvent_RoundComplete( team )
		}
		else
		{
			SetGameState( eGameState.WinnerDetermined )
			ScoreEvent_MatchComplete( team )
			// MVP and Top-3 stats are recorded once per match inside mp/_stats.nut::RecordMatchEndStats().
		}
	}
}

void function SetTimeoutWinnerDecisionFunc( int functionref() callback )
{
	file.timeoutWinnerDecisionFunc = callback
}

void function SetCallback_TryUseProjectileReplay( bool functionref( entity victim, entity attacker, var damageInfo, bool isRoundEnd ) callback )
{
	file.shouldTryUseProjectileReplayCallback = callback
}

void function AddCallback_OnRoundEndCleanup( void functionref() callback )
{
	file.roundEndCleanupCallbacks.append( callback )
}

void function SetShouldUsePickLoadoutScreen( bool shouldUse )
{
	file.usePickLoadoutScreen = shouldUse
}

void function SetShouldSpectateInPickLoadoutScreen( bool shouldSpec )
{
	file.spectateInPickLoadoutScreen = shouldSpec
}

bool function SpectatePlayerDuringPickLoadout()
{
	return ( file.usePickLoadoutScreen && file.spectateInPickLoadoutScreen )
}

void function SetSwitchSidesBased( bool switchSides )
{
	file.switchSidesBased = switchSides

	if ( switchSides )
		SetServerVar( "switchedSides", 0 )
	else
		SetServerVar( "switchedSides", null )
}

void function SetSuddenDeathBased( bool suddenDeathBased )
{
	file.suddenDeathBased = suddenDeathBased
}

void function SetTimerBased( bool timerBased )
{
	file.timerBased = timerBased
}

void function SetShouldUseRoundWinningKillReplay( bool shouldUse )
{
	SetServerVar( "roundWinningKillReplayEnabled", shouldUse )
}

void function SetRoundWinningKillReplayKillClasses( bool pilot, bool titan )
{
	file.roundWinningKillReplayTrackPilotKills = pilot
	file.roundWinningKillReplayTrackTitanKills = titan // player kills in titans should get tracked anyway, might be worth renaming this
}

void function SetRoundWinningKillReplayAttacker( entity attacker, int inflictorEHandle = -1 )
{
	file.roundWinningKillReplayTime = Time()
	file.roundWinningKillReplayHealthFrac = GetHealthFrac( attacker )
	file.roundWinningKillReplayAttacker = attacker
	file.roundWinningKillReplayInflictorEHandle = inflictorEHandle == -1 ? attacker.GetEncodedEHandle() : inflictorEHandle
	file.roundWinningKillReplayTimeOfDeath = Time()
}










/*
 ██████ ██    ██ ███████ ████████  ██████  ███    ███     ███████ ████████  █████  ██████  ████████
██      ██    ██ ██         ██    ██    ██ ████  ████     ██         ██    ██   ██ ██   ██    ██
██      ██    ██ ███████    ██    ██    ██ ██ ████ ██     ███████    ██    ███████ ██████     ██
██      ██    ██      ██    ██    ██    ██ ██  ██  ██          ██    ██    ██   ██ ██   ██    ██
 ██████  ██████  ███████    ██     ██████  ██      ██     ███████    ██    ██   ██ ██   ██    ██
*/

void function GameStateEnter_WaitingForCustomStart()
{
	// unused in release, comments indicate this was supposed to be used for an e3 demo
	// perhaps games in this demo were manually started by an employee? no clue really
}










/*
██     ██  █████  ██ ████████ ██ ███    ██  ██████      ███████  ██████  ██████      ██████  ██       █████  ██    ██ ███████ ██████  ███████
██     ██ ██   ██ ██    ██    ██ ████   ██ ██           ██      ██    ██ ██   ██     ██   ██ ██      ██   ██  ██  ██  ██      ██   ██ ██
██  █  ██ ███████ ██    ██    ██ ██ ██  ██ ██   ███     █████   ██    ██ ██████      ██████  ██      ███████   ████   █████   ██████  ███████
██ ███ ██ ██   ██ ██    ██    ██ ██  ██ ██ ██    ██     ██      ██    ██ ██   ██     ██      ██      ██   ██    ██    ██      ██   ██      ██
 ███ ███  ██   ██ ██    ██    ██ ██   ████  ██████      ██       ██████  ██   ██     ██      ███████ ██   ██    ██    ███████ ██   ██ ███████
*/

void function GameStateEnter_WaitingForPlayers()
{
	foreach ( entity player in GetPlayerArray() )
		WaitingForPlayers_ClientConnected( player )

	thread WaitForPlayers() // like 90% sure there should be a way to get number of loading clients on server but idk it
}

void function WaitForPlayers( )
{
	// note: atm if someone disconnects as this happens the game will just wait forever
	float endTime = Time() + 30.0

	while ( ( GetPendingClientsCount() != 0 && endTime > Time() ) || GetPlayerArray().len() == 0 )
		WaitFrame()

	print( "done waiting!" )

	wait 1.0 // bit nicer
	if ( file.usePickLoadoutScreen )
		SetGameState( eGameState.PickLoadout )
	else
		SetGameState( eGameState.Prematch )
}

void function WaitingForPlayers_ClientConnected( entity player )
{
	if ( GetGameState() == eGameState.WaitingForPlayers )
		ScreenFadeToBlackForever( player, 0.0 )
}









/*
██████  ██  ██████ ██   ██     ██       ██████   █████  ██████   ██████  ██    ██ ████████
██   ██ ██ ██      ██  ██      ██      ██    ██ ██   ██ ██   ██ ██    ██ ██    ██    ██
██████  ██ ██      █████       ██      ██    ██ ███████ ██   ██ ██    ██ ██    ██    ██
██      ██ ██      ██  ██      ██      ██    ██ ██   ██ ██   ██ ██    ██ ██    ██    ██
██      ██  ██████ ██   ██     ███████  ██████  ██   ██ ██████   ██████   ██████     ██
*/

void function GameStateEnter_PickLoadout()
{
	thread GameStateEnter_PickLoadout_Threaded()
}

void function GameStateEnter_PickLoadout_Threaded()
{
	float pickloadoutLength = 20.0 // may need tweaking
	SetServerVar( "minPickLoadOutTime", Time() + pickloadoutLength )

	// titan selection menu can change minPickLoadOutTime so we need to wait manually until we hit the time
	while ( Time() < GetServerVar( "minPickLoadOutTime" ) )
		WaitFrame()

	SetGameState( eGameState.Prematch )
}










/*
██████  ██████  ███████ ███    ███  █████  ████████  ██████ ██   ██
██   ██ ██   ██ ██      ████  ████ ██   ██    ██    ██      ██   ██
██████  ██████  █████   ██ ████ ██ ███████    ██    ██      ███████
██      ██   ██ ██      ██  ██  ██ ██   ██    ██    ██      ██   ██
██      ██   ██ ███████ ██      ██ ██   ██    ██     ██████ ██   ██
*/

void function GameStateEnter_Prematch()
{
	int timeLimit = GameMode_GetTimeLimit( GAMETYPE ) * 60
	if ( file.switchSidesBased )
		timeLimit /= 2 // endtime is half of total per side

	SetServerVar( "gameEndTime", Time() + timeLimit + ClassicMP_GetIntroLength() )
	SetServerVar( "roundEndTime", Time() + ClassicMP_GetIntroLength() + GameMode_GetRoundTimeLimit( GAMETYPE ) * 60 )

	if ( !GetClassicMPMode() && !ClassicMP_ShouldTryIntroAndEpilogueWithoutClassicMP() )
		thread StartGameWithoutClassicMP()

	// Initialise any spectators. Hopefully they are all initialised already in CodeCallback_OnClientConnectionCompleted
	// (_base_gametype_mp.gnut) but for modes like LTS this doesn't seem to happen late enough to work properly.
	foreach ( player in GetPlayerArray() )
	{
		if ( IsPrivateMatchSpectator( player ) )
			InitialisePrivateMatchSpectatorPlayer( player )
	}
}

void function StartGameWithoutClassicMP()
{
	foreach ( entity player in GetPlayerArray() )
		if ( IsAlive( player ) )
			player.Die()

	WaitFrame() // wait for callbacks to finish

	// need these otherwise game will complain
	SetServerVar( "gameStartTime", Time() )
	SetServerVar( "roundStartTime", Time() )

	foreach ( entity player in GetPlayerArray() )
	{
		if ( !IsPrivateMatchSpectator( player ) )
			RespawnAsPilot( player )

		ScreenFadeFromBlack( player, 0 )
	}

	SetGameState( eGameState.Playing )
}










/*
██████  ██       █████  ██    ██ ██ ███    ██  ██████
██   ██ ██      ██   ██  ██  ██  ██ ████   ██ ██
██████  ██      ███████   ████   ██ ██ ██  ██ ██   ███
██      ██      ██   ██    ██    ██ ██  ██ ██ ██    ██
██      ███████ ██   ██    ██    ██ ██   ████  ██████
*/

void function GameStateEnter_Playing()
{
	thread GameStateEnter_Playing_Threaded()
}

void function GameStateEnter_Playing_Threaded()
{
	WaitFrame() // ensure timelimits are all properly set

	thread DialoguePlayNormal() // runs dialogue play function

	while ( GetGameState() == eGameState.Playing )
	{
		// could cache these, but what if we update it midgame?
		float endTime
		if ( IsRoundBased() )
			endTime = expect float( GetServerVar( "roundEndTime" ) )
		else
			endTime = expect float( GetServerVar( "gameEndTime" ) )

		// time's up!
		if ( Time() >= endTime && file.timerBased )
		{
			int winningTeam
			if ( file.timeoutWinnerDecisionFunc != null )
				winningTeam = file.timeoutWinnerDecisionFunc()
			else
				winningTeam = GetWinningTeamWithFFASupport()

			if ( file.switchSidesBased && !file.hasSwitchedSides && !IsRoundBased() ) // in roundbased modes, we handle this in setwinner
				SetGameState( eGameState.SwitchingSides )
			else if ( file.suddenDeathBased && winningTeam == TEAM_UNASSIGNED ) // suddendeath if we draw and suddendeath is enabled and haven't switched sides
			{
				if ( CanGameProcessToSuddenDeath() )
					SetGameState( eGameState.SuddenDeath )
			}
			else
				SetWinner( winningTeam )
		}

		WaitFrame()
	}
}










/*
██     ██ ██ ███    ██ ███    ██ ███████ ██████      ██████  ███████ ████████ ███████ ██████  ███    ███ ██ ███    ██ ███████ ██████
██     ██ ██ ████   ██ ████   ██ ██      ██   ██     ██   ██ ██         ██    ██      ██   ██ ████  ████ ██ ████   ██ ██      ██   ██
██  █  ██ ██ ██ ██  ██ ██ ██  ██ █████   ██████      ██   ██ █████      ██    █████   ██████  ██ ████ ██ ██ ██ ██  ██ █████   ██   ██
██ ███ ██ ██ ██  ██ ██ ██  ██ ██ ██      ██   ██     ██   ██ ██         ██    ██      ██   ██ ██  ██  ██ ██ ██  ██ ██ ██      ██   ██
 ███ ███  ██ ██   ████ ██   ████ ███████ ██   ██     ██████  ███████    ██    ███████ ██   ██ ██      ██ ██ ██   ████ ███████ ██████
*/

// these are likely innacurate
const float ROUND_END_FADE_KILLREPLAY = 1.0
const float ROUND_END_DELAY_KILLREPLAY = 3.0
const float ROUND_END_FADE_NOKILLREPLAY = 8.0
const float ROUND_END_DELAY_NOKILLREPLAY = 10.0

void function GameStateEnter_WinnerDetermined()
{
	thread GameStateEnter_WinnerDetermined_Threaded()
}

void function GameStateEnter_WinnerDetermined_Threaded()
{
	// do win announcement
	int winningTeam = GetWinningTeamWithFFASupport()

	DialoguePlayWinnerDetermined() // play a faction dialogue when winner is determined

	foreach ( entity player in GetPlayerArray() )
	{
		int announcementSubstr
		if ( winningTeam != TEAM_UNASSIGNED )
			announcementSubstr = player.GetTeam() == winningTeam ? file.announceRoundWinnerWinningSubstr : file.announceRoundWinnerLosingSubstr

		if ( IsRoundBased() )
			Remote_CallFunction_NonReplay( player, "ServerCallback_AnnounceRoundWinner", winningTeam, announcementSubstr, ROUND_WINNING_KILL_REPLAY_SCREEN_FADE_TIME, GameRules_GetTeamScore2( TEAM_IMC ), GameRules_GetTeamScore2( TEAM_MILITIA ) )
		else
			Remote_CallFunction_NonReplay( player, "ServerCallback_AnnounceWinner", winningTeam, announcementSubstr, ROUND_WINNING_KILL_REPLAY_SCREEN_FADE_TIME )

		if ( player.GetTeam() == winningTeam )
			UnlockAchievement( player, achievements.MP_WIN )
	}

	WaitFrame() // wait a frame so other scripts can setup killreplay stuff

	// set gameEndTime to current time, so hud doesn't display time left in the match
	SetServerVar( "gameEndTime", Time() )
	SetServerVar( "roundEndTime", Time() )

	entity replayAttacker = file.roundWinningKillReplayAttacker
	bool doReplay = Replay_IsEnabled() && IsRoundWinningKillReplayEnabled() && IsValid( replayAttacker ) && !ClassicMP_ShouldRunEpilogue()
				 && Time() - file.roundWinningKillReplayTime <= ROUND_WINNING_KILL_REPLAY_LENGTH_OF_REPLAY && winningTeam != TEAM_UNASSIGNED

	float replayLength = 2.0 // extra delay if no replay
	if ( doReplay )
	{
		bool killcamsWereEnabled = KillcamsEnabled()
		if ( killcamsWereEnabled ) // dont want killcams to interrupt stuff
			SetKillcamsEnabled( false )

		replayLength = ROUND_WINNING_KILL_REPLAY_LENGTH_OF_REPLAY
		if ( "respawnTime" in replayAttacker.s && Time() - replayAttacker.s.respawnTime < replayLength )
			replayLength += Time() - expect float ( replayAttacker.s.respawnTime )

		SetServerVar( "roundWinningKillReplayEntHealthFrac", file.roundWinningKillReplayHealthFrac )

		foreach ( entity player in GetPlayerArray() )
			thread PlayerWatchesRoundWinningKillReplay( player, replayLength )

		wait ROUND_WINNING_KILL_REPLAY_SCREEN_FADE_TIME
		CleanUpEntitiesForRoundEnd() // fade should be done by this point, so cleanup stuff now when people won't see
		wait replayLength

		WaitFrame() // prevent a race condition with PlayerWatchesRoundWinningKillReplay
		file.roundWinningKillReplayAttacker = null // clear this
		file.roundWinningKillReplayInflictorEHandle = -1

		if ( killcamsWereEnabled )
			SetKillcamsEnabled( true )
	}
	else if ( IsRoundBased() || !ClassicMP_ShouldRunEpilogue() )
	{
		// these numbers are temp and should really be based on consts of some kind
		foreach( entity player in GetPlayerArray() )
		{
			player.FreezeControlsOnServer()
			ScreenFadeToBlackForever( player, 4.0 )
		}

		wait ROUND_WINNING_KILL_REPLAY_LENGTH_OF_REPLAY
		CleanUpEntitiesForRoundEnd() // fade should be done by this point, so cleanup stuff now when people won't see

		foreach( entity player in GetPlayerArray() )
			player.UnfreezeControlsOnServer()
	}

	if ( IsRoundBased() )
	{
		svGlobal.levelEnt.Signal( "RoundEnd" )
		int roundsPlayed = expect int ( GetServerVar( "roundsPlayed" ) )
		SetServerVar( "roundsPlayed", roundsPlayed + 1 )

		int winningTeam = GetWinningTeamWithFFASupport()

		int highestScore = GameRules_GetTeamScore( winningTeam )
		int roundScoreLimit = GameMode_GetRoundScoreLimit( GAMETYPE )

		if ( highestScore >= roundScoreLimit )
		{
			ScoreEvent_MatchComplete( winningTeam )
			RegisterChallenges_OnMatchEnd()
			if ( ClassicMP_ShouldRunEpilogue() )
			{
				ClassicMP_SetupEpilogue()
				SetGameState( eGameState.Epilogue )
			}
			else
				SetGameState( eGameState.Postmatch )
		}
		else if ( file.switchSidesBased && !file.hasSwitchedSides && highestScore >= ( roundScoreLimit.tofloat() / 2.0 ) ) // round up
			SetGameState( eGameState.SwitchingSides ) // note: switchingsides will handle setting to pickloadout and prematch by itself
		else if ( file.usePickLoadoutScreen )
			SetGameState( eGameState.PickLoadout )
		else
			SetGameState ( eGameState.Prematch )
	}
	else
	{
		RegisterChallenges_OnMatchEnd()
		if ( ClassicMP_ShouldRunEpilogue() )
		{
			ClassicMP_SetupEpilogue()
			SetGameState( eGameState.Epilogue )
		}
		else
			SetGameState( eGameState.Postmatch )
	}
}

void function PlayerWatchesRoundWinningKillReplay( entity player, float replayLength )
{
	// end if player dcs
	player.EndSignal( "OnDestroy" )

	player.FreezeControlsOnServer()
	ScreenFadeToBlackForever( player, ROUND_WINNING_KILL_REPLAY_SCREEN_FADE_TIME )
	wait ROUND_WINNING_KILL_REPLAY_SCREEN_FADE_TIME

	player.SetPredictionEnabled( false ) // prediction fucks with replays

	entity attacker = file.roundWinningKillReplayAttacker
	if ( IsValid( attacker ) )
	{
		player.SetKillReplayDelay( Time() - replayLength, THIRD_PERSON_KILL_REPLAY_ALWAYS )
		player.SetKillReplayInflictorEHandle( file.roundWinningKillReplayInflictorEHandle )
		if ( IsValid( file.roundWinningKillReplayVictim ) )
			player.SetKillReplayVictim( file.roundWinningKillReplayVictim )
		player.SetViewIndex( attacker.GetIndexForEntity() )
		player.SetIsReplayRoundWinning( true )
	}

	if ( replayLength >= ROUND_WINNING_KILL_REPLAY_LENGTH_OF_REPLAY - 0.5 ) // only do fade if close to full length replay
	{
		// this doesn't work because fades don't work on players that are in a replay, unsure how official servers do this
		wait replayLength - 2.0
		ScreenFadeToBlackForever( player, 2.0 )

		wait 2.0
	}
	else
		wait replayLength

	//player.SetPredictionEnabled( true ) doesn't seem needed, as native code seems to set this on respawn
	player.ClearReplayDelay()
	player.ClearViewEntity()
	player.UnfreezeControlsOnServer()
}










/*
███████ ██     ██ ██ ████████  ██████ ██   ██ ██ ███    ██  ██████      ███████ ██ ██████  ███████ ███████
██      ██     ██ ██    ██    ██      ██   ██ ██ ████   ██ ██           ██      ██ ██   ██ ██      ██
███████ ██  █  ██ ██    ██    ██      ███████ ██ ██ ██  ██ ██   ███     ███████ ██ ██   ██ █████   ███████
     ██ ██ ███ ██ ██    ██    ██      ██   ██ ██ ██  ██ ██ ██    ██          ██ ██ ██   ██ ██           ██
███████  ███ ███  ██    ██     ██████ ██   ██ ██ ██   ████  ██████      ███████ ██ ██████  ███████ ███████
*/

void function GameStateEnter_SwitchingSides()
{
	thread GameStateEnter_SwitchingSides_Threaded()
}

void function GameStateEnter_SwitchingSides_Threaded()
{
	bool killcamsWereEnabled = KillcamsEnabled()
	if ( killcamsWereEnabled ) // dont want killcams to interrupt stuff
		SetKillcamsEnabled( false )

	WaitFrame() // wait a frame so callbacks can set killreplay info

	entity replayAttacker = file.roundWinningKillReplayAttacker
	bool doReplay = Replay_IsEnabled() && IsRoundWinningKillReplayEnabled() && IsValid( replayAttacker ) && !IsRoundBased() // for roundbased modes, we've already done the replay
				 && Time() - file.roundWinningKillReplayTime <= SWITCHING_SIDES_DELAY

	float replayLength = SWITCHING_SIDES_DELAY_REPLAY // extra delay if no replay
	if ( doReplay )
	{
		replayLength = SWITCHING_SIDES_DELAY
		if ( "respawnTime" in replayAttacker.s && Time() - replayAttacker.s.respawnTime < replayLength )
			replayLength += Time() - expect float ( replayAttacker.s.respawnTime )

		SetServerVar( "roundWinningKillReplayEntHealthFrac", file.roundWinningKillReplayHealthFrac )
	}

	foreach ( entity player in GetPlayerArray() )
		thread PlayerWatchesSwitchingSidesKillReplay( player, doReplay, replayLength )

	wait SWITCHING_SIDES_DELAY_REPLAY
	CleanUpEntitiesForRoundEnd() // fade should be done by this point, so cleanup stuff now when people won't see
	wait replayLength

	if ( killcamsWereEnabled )
		SetKillcamsEnabled( true )

	file.hasSwitchedSides = true
	svGlobal.levelEnt.Signal( "RoundEnd" ) // might be good to get a new signal for this? not 100% necessary tho i think
	SetServerVar( "switchedSides", 1 )
	file.roundWinningKillReplayAttacker = null // reset this after replay
	file.roundWinningKillReplayInflictorEHandle = -1

	if ( file.usePickLoadoutScreen )
		SetGameState( eGameState.PickLoadout )
	else
		SetGameState ( eGameState.Prematch )
}

void function PlayerWatchesSwitchingSidesKillReplay( entity player, bool doReplay, float replayLength )
{
	player.EndSignal( "OnDestroy" )
	player.FreezeControlsOnServer()

	ScreenFadeToBlackForever( player, SWITCHING_SIDES_DELAY_REPLAY ) // automatically cleared
	wait SWITCHING_SIDES_DELAY_REPLAY

	if ( doReplay )
	{
		player.SetPredictionEnabled( false ) // prediction fucks with replays

		// delay seems weird for switchingsides? ends literally the frame the flag is collected

		entity attacker = file.roundWinningKillReplayAttacker
		if ( IsValid( attacker ) )
		{
			player.SetKillReplayDelay( Time() - replayLength, THIRD_PERSON_KILL_REPLAY_ALWAYS )
			player.SetKillReplayInflictorEHandle( file.roundWinningKillReplayInflictorEHandle )
			if ( IsValid( file.roundWinningKillReplayVictim ) )
				player.SetKillReplayVictim( file.roundWinningKillReplayVictim )
			player.SetViewIndex( attacker.GetIndexForEntity() )
			player.SetIsReplayRoundWinning( true )
		}

		if ( replayLength >= SWITCHING_SIDES_DELAY - 0.5 ) // only do fade if close to full length replay
		{
			// this doesn't work because fades don't work on players that are in a replay, unsure how official servers do this
			wait replayLength - ROUND_WINNING_KILL_REPLAY_SCREEN_FADE_TIME
			ScreenFadeToBlackForever( player, ROUND_WINNING_KILL_REPLAY_SCREEN_FADE_TIME )

			wait ROUND_WINNING_KILL_REPLAY_SCREEN_FADE_TIME
		}
		else
			wait replayLength
	}
	else
		wait SWITCHING_SIDES_DELAY_REPLAY // extra delay if no replay

	//player.SetPredictionEnabled( true ) doesn't seem needed, as native code seems to set this on respawn
	player.ClearReplayDelay()
	player.ClearViewEntity()
}










/*
███████ ██    ██ ██████  ██████  ███████ ███    ██     ██████  ███████  █████  ████████ ██   ██
██      ██    ██ ██   ██ ██   ██ ██      ████   ██     ██   ██ ██      ██   ██    ██    ██   ██
███████ ██    ██ ██   ██ ██   ██ █████   ██ ██  ██     ██   ██ █████   ███████    ██    ███████
     ██ ██    ██ ██   ██ ██   ██ ██      ██  ██ ██     ██   ██ ██      ██   ██    ██    ██   ██
███████  ██████  ██████  ██████  ███████ ██   ████     ██████  ███████ ██   ██    ██    ██   ██
*/

void function GameStateEnter_SuddenDeath()
{
	// disable respawns, suddendeath calling is done on a kill callback
	SetRespawnsEnabled( false )
	file.enteredSuddenDeath = true

	// defensive fixes, so game won't stick in SuddenDeath forever
	if ( SuddenDeathCheckTeamPlayers() )
	{
		foreach ( entity player in GetPlayerArray() )
			PlaySuddenDeathDialogueBasedOnFaction( player )
	}
}

bool function SuddenDeathCheckTeamPlayers()
{
	if ( IsFFAGame() )
	{
		array<int> teamsWithLivingPlayers
		foreach ( entity player in GetPlayerArray_Alive() )
		{
			if ( !teamsWithLivingPlayers.contains( player.GetTeam() ) )
				teamsWithLivingPlayers.append( player.GetTeam() )
		}

		if ( teamsWithLivingPlayers.len() == 1 )
		{
			SetWinner( teamsWithLivingPlayers[ 0 ], "#GAMEMODE_ENEMY_PILOTS_ELIMINATED", "#GAMEMODE_FRIENDLY_PILOTS_ELIMINATED" )
			return false
		}
		else if ( teamsWithLivingPlayers.len() == 0 )
		{
			SetWinner( TEAM_UNASSIGNED )
			return false
		}
	}
	else
	{
		bool mltEliminated = GetPlayerArrayOfTeam_Alive( TEAM_MILITIA ).len() < 1
		bool imcEliminated = GetPlayerArrayOfTeam_Alive( TEAM_IMC ).len() < 1

		if ( mltEliminated && imcEliminated )
		{
			SetWinner( TEAM_UNASSIGNED )
			return false
		}
		else if ( mltEliminated )
		{
			SetWinner( TEAM_IMC, "#GAMEMODE_ENEMY_PILOTS_ELIMINATED", "#GAMEMODE_FRIENDLY_PILOTS_ELIMINATED" )
			return false
		}
		else if ( imcEliminated )
		{
			SetWinner( TEAM_MILITIA, "#GAMEMODE_ENEMY_PILOTS_ELIMINATED", "#GAMEMODE_FRIENDLY_PILOTS_ELIMINATED" )
			return false
		}
	}

	return true
}

bool function CanGameProcessToSuddenDeath()
{
	if ( IsFFAGame() )
	{
		array<int> teamsNotEmpty
		foreach ( entity player in GetPlayerArray() )
		{
			if ( !teamsNotEmpty.contains( player.GetTeam() ) )
				teamsNotEmpty.append( player.GetTeam() )
		}

		if ( teamsNotEmpty.len() == 1 )
		{
			SetWinner( teamsNotEmpty[ 0 ], "#GAMEMODE_ENEMY_PILOTS_ELIMINATED", "#GAMEMODE_FRIENDLY_PILOTS_ELIMINATED" )
			return false
		}
		else if ( teamsNotEmpty.len() == 0 )
		{
			SetWinner( TEAM_UNASSIGNED )
			return false
		}
	}
	else
	{
		bool mltTeamEmpty = GetPlayerArrayOfTeam( TEAM_MILITIA ).len() < 1
		bool imcTeamEmpty = GetPlayerArrayOfTeam( TEAM_IMC ).len() < 1

		if ( mltTeamEmpty && imcTeamEmpty )
		{
			SetWinner( TEAM_UNASSIGNED )
			return false
		}
		else if ( mltTeamEmpty )
		{
			SetWinner( TEAM_IMC, "#GAMEMODE_ENEMY_PILOTS_ELIMINATED", "#GAMEMODE_FRIENDLY_PILOTS_ELIMINATED" )
			return false
		}
		else if ( imcTeamEmpty )
		{
			SetWinner( TEAM_MILITIA, "#GAMEMODE_ENEMY_PILOTS_ELIMINATED", "#GAMEMODE_FRIENDLY_PILOTS_ELIMINATED" )
			return false
		}
	}

	return true
}

void function PlaySuddenDeathDialogueBasedOnFaction( entity player )
{
	switch ( GetFactionChoice( player ) )
	{
		case "faction_marauder":
			EmitSoundOnEntityOnlyToPlayer( player, player, "diag_mcor_sarah_mp_suddenDeath" )
			return
		case "faction_apex":
			EmitSoundOnEntityOnlyToPlayer( player, player, "diag_imc_blisk_mp_suddenDeath" )
			return
		case "faction_vinson":
			EmitSoundOnEntityOnlyToPlayer( player, player, "diag_imc_ash_mp_suddenDeath" )
			return
		case "faction_aces":
			EmitSoundOnEntityOnlyToPlayer( player, player, "diag_mcor_barker_mp_suddenDeath" )
			return
		case "faction_64":
			EmitSoundOnEntityOnlyToPlayer( player, player, "diag_mcor_gates_mp_suddenDeath" )
			return
		case "faction_ares":
			EmitSoundOnEntityOnlyToPlayer( player, player, "diag_imc_marder_mp_suddenDeath" )
			return
		case "faction_marvin":
			EmitSoundOnEntityOnlyToPlayer( player, player, "diag_mcor_marvin_mp_suddenDeath" )
			return
	}
}










/*
██████   ██████  ███████ ████████ ███    ███  █████  ████████  ██████ ██   ██
██   ██ ██    ██ ██         ██    ████  ████ ██   ██    ██    ██      ██   ██
██████  ██    ██ ███████    ██    ██ ████ ██ ███████    ██    ██      ███████
██      ██    ██      ██    ██    ██  ██  ██ ██   ██    ██    ██      ██   ██
██       ██████  ███████    ██    ██      ██ ██   ██    ██     ██████ ██   ██
*/

void function GameStateEnter_Postmatch()
{
	foreach ( entity player in GetPlayerArray() )
	{
		player.FreezeControlsOnServer()
		thread ForceFadeToBlack( player )
	}

	thread GameStateEnter_Postmatch_Threaded()
}

void function GameStateEnter_Postmatch_Threaded()
{
	wait GAME_POSTMATCH_LENGTH

	GameRules_EndMatch()
}

void function ForceFadeToBlack( entity player )
{
	// todo: check if this is still necessary
	player.EndSignal( "OnDestroy" )

	// hack until i figure out what deathcam stuff is causing fadetoblacks to be cleared
	while ( true )
	{
		WaitFrame()
		ScreenFadeToBlackForever( player, 0.0 )
	}
}










/*
██   ██ ██ ██      ██           ██████  █████  ██      ██      ██████   █████   ██████ ██   ██ ███████
██  ██  ██ ██      ██          ██      ██   ██ ██      ██      ██   ██ ██   ██ ██      ██  ██  ██
█████   ██ ██      ██          ██      ███████ ██      ██      ██████  ███████ ██      █████   ███████
██  ██  ██ ██      ██          ██      ██   ██ ██      ██      ██   ██ ██   ██ ██      ██  ██       ██
██   ██ ██ ███████ ███████      ██████ ██   ██ ███████ ███████ ██████  ██   ██  ██████ ██   ██ ███████
*/

void function OnPlayerKilled( entity victim, entity attacker, var damageInfo )
{
	if ( !GamePlayingOrSuddenDeath() )
	{
		if ( file.gameWonThisFrame )
		{
			if ( file.hasKillForGameWonThisFrame )
				return
		}
		else
			return
	}

	entity inflictor = DamageInfo_GetInflictor( damageInfo )
	bool shouldUseInflictor = IsValid( inflictor ) && ShouldTryUseProjectileReplay( victim, attacker, damageInfo, true )

	// set round winning killreplay info here if we're tracking pilot kills
	// todo: make this not count environmental deaths like falls, unsure how to prevent this
	if ( file.roundWinningKillReplayTrackPilotKills && victim != attacker && attacker != svGlobal.worldspawn && IsValid( attacker ) )
	{
		if ( file.gameWonThisFrame )
			file.hasKillForGameWonThisFrame = true
		file.roundWinningKillReplayTime = Time()
		file.roundWinningKillReplayVictim = victim
		file.roundWinningKillReplayAttacker = attacker
		file.roundWinningKillReplayInflictorEHandle = ( shouldUseInflictor ? inflictor : attacker ).GetEncodedEHandle()
		file.roundWinningKillReplayMethodOfDeath = DamageInfo_GetDamageSourceIdentifier( damageInfo )
		file.roundWinningKillReplayTimeOfDeath = Time()
		file.roundWinningKillReplayHealthFrac = GetHealthFrac( attacker )
	}

	if ( ( Riff_EliminationMode() == eEliminationMode.Titans || Riff_EliminationMode() == eEliminationMode.PilotsTitans ) && victim.IsTitan() ) // need an extra check for this
		OnTitanKilled( victim, damageInfo )

	if ( !GamePlayingOrSuddenDeath() )
		return

	// note: pilotstitans is just win if enemy team runs out of either pilots or titans
	if ( IsPilotEliminationBased() || GetGameState() == eGameState.SuddenDeath )
	{
		if ( GetPlayerArrayOfTeam_Alive( victim.GetTeam() ).len() == 0 )
		{
			// for ffa we need to manually get the last team alive
			if ( IsFFAGame() )
			{
				array<int> teamsWithLivingPlayers
				foreach ( entity player in GetPlayerArray_Alive() )
				{
					if ( !teamsWithLivingPlayers.contains( player.GetTeam() ) )
						teamsWithLivingPlayers.append( player.GetTeam() )
				}

				if ( teamsWithLivingPlayers.len() == 1 )
					SetWinner( teamsWithLivingPlayers[ 0 ], "#GAMEMODE_ENEMY_PILOTS_ELIMINATED", "#GAMEMODE_FRIENDLY_PILOTS_ELIMINATED" )
				else if ( teamsWithLivingPlayers.len() == 0 ) // failsafe: only team was the dead one
					SetWinner( TEAM_UNASSIGNED, "#GAMEMODE_ENEMY_PILOTS_ELIMINATED", "#GAMEMODE_FRIENDLY_PILOTS_ELIMINATED" ) // this is fine in ffa
			}
			else
				SetWinner( GetOtherTeam( victim.GetTeam() ), "#GAMEMODE_ENEMY_PILOTS_ELIMINATED", "#GAMEMODE_FRIENDLY_PILOTS_ELIMINATED" )
		}
	}
}

void function OnTitanKilled( entity victim, var damageInfo )
{
	if ( !GamePlayingOrSuddenDeath() )
	{
		if ( file.gameWonThisFrame )
		{
			if ( file.hasKillForGameWonThisFrame )
				return
		}
		else
			return
	}

	entity inflictor = DamageInfo_GetInflictor( damageInfo )
	bool shouldUseInflictor = IsValid( inflictor ) && ShouldTryUseProjectileReplay( victim, DamageInfo_GetAttacker( damageInfo ), damageInfo, true )

	// set round winning killreplay info here if we're tracking titan kills
	// todo: make this not count environmental deaths like falls, unsure how to prevent this
	entity attacker = DamageInfo_GetAttacker( damageInfo )
	if ( file.roundWinningKillReplayTrackTitanKills && victim != attacker && attacker != svGlobal.worldspawn && IsValid( attacker ) )
	{
		if ( file.gameWonThisFrame )
			file.hasKillForGameWonThisFrame = true
		file.roundWinningKillReplayTime = Time()
		file.roundWinningKillReplayVictim = victim
		file.roundWinningKillReplayAttacker = attacker
		file.roundWinningKillReplayInflictorEHandle = ( shouldUseInflictor ? inflictor : attacker ).GetEncodedEHandle()
		file.roundWinningKillReplayMethodOfDeath = DamageInfo_GetDamageSourceIdentifier( damageInfo )
		file.roundWinningKillReplayTimeOfDeath = Time()
		file.roundWinningKillReplayHealthFrac = GetHealthFrac( attacker )
	}

	if ( !GamePlayingOrSuddenDeath() )
		return

	// note: pilotstitans is just win if enemy team runs out of either pilots or titans
	if ( IsTitanEliminationBased() )
	{
		int livingTitans
		foreach ( entity titan in GetTitanArrayOfTeam( victim.GetTeam() ) )
			livingTitans++

		if ( livingTitans == 0 )
		{
			// for ffa we need to manually get the last team alive
			if ( IsFFAGame() )
			{
				array<int> teamsWithLivingTitans
				foreach ( entity titan in GetTitanArray() )
				{
					if ( !teamsWithLivingTitans.contains( titan.GetTeam() ) )
						teamsWithLivingTitans.append( titan.GetTeam() )
				}

				if ( teamsWithLivingTitans.len() == 1 )
					SetWinner( teamsWithLivingTitans[ 0 ], "#GAMEMODE_ENEMY_TITANS_DESTROYED", "#GAMEMODE_FRIENDLY_TITANS_DESTROYED" )
				else if ( teamsWithLivingTitans.len() == 0 ) // failsafe: only team was the dead one
					SetWinner( TEAM_UNASSIGNED, "#GAMEMODE_ENEMY_TITANS_DESTROYED", "#GAMEMODE_FRIENDLY_TITANS_DESTROYED" ) // this is fine in ffa
			}
			else
				SetWinner( GetOtherTeam( victim.GetTeam() ), "#GAMEMODE_ENEMY_TITANS_DESTROYED", "#GAMEMODE_FRIENDLY_TITANS_DESTROYED" )
		}
	}
}










/*
████████  ██████   ██████  ██          ███████ ██    ██ ███    ██  ██████ ████████ ██  ██████  ███    ██ ███████
   ██    ██    ██ ██    ██ ██          ██      ██    ██ ████   ██ ██         ██    ██ ██    ██ ████   ██ ██
   ██    ██    ██ ██    ██ ██          █████   ██    ██ ██ ██  ██ ██         ██    ██ ██    ██ ██ ██  ██ ███████
   ██    ██    ██ ██    ██ ██          ██      ██    ██ ██  ██ ██ ██         ██    ██ ██    ██ ██  ██ ██      ██
   ██     ██████   ██████  ███████     ██       ██████  ██   ████  ██████    ██    ██  ██████  ██   ████ ███████
*/

void function CleanUpEntitiesForRoundEnd()
{
	// this function should clean up any and all entities that need to be removed between rounds, ideally at a point where it isn't noticable to players
	SetPlayerDeathsHidden( true ) // hide death sounds and such so people won't notice they're dying
	bool isFD = GameRules_GetGameMode() == FD

	foreach ( entity player in GetPlayerArray() )
	{
		ClearTitanAvailable( player )
		PROTO_CleanupTrackedProjectiles( player )
		player.SetPlayerNetInt( "batteryCount", 0 )
		if ( isFD )
		{
			player.ClearInvulnerable()
			player.SetNoTarget( false )
			player.ClearParent()
		}
		if ( IsAlive( player ) )
			player.Die( svGlobal.worldspawn, svGlobal.worldspawn, { damageSourceId = eDamageSourceId.round_end } )
	}

	ClearAllTitanAndRespawnAvailable()

	foreach ( entity npc in GetNPCArray() )
	{
		if ( !IsValid( npc ) || !IsAlive( npc ) )
			continue
		if ( isFD && ( npc.e.fd_roundDeployed != -1 || npc.ai.buddhaMode ) ) // FD uses this var to preserve turrets/harvester across wave retries
			continue
		// kill rather than destroy, as destroying will cause issues with children which is an issue especially for dropships and titans
		npc.Die( svGlobal.worldspawn, svGlobal.worldspawn, { damageSourceId = eDamageSourceId.round_end } )
	}

	// destroy weapons
	ClearDroppedWeapons()

	foreach ( entity battery in GetEntArrayByClass_Expensive( "item_titan_battery" ) )
		battery.Destroy()

	// allow other scripts to clean stuff up too
	svGlobal.levelEnt.Signal( "CleanUpEntitiesForRoundEnd" )
	foreach ( void functionref() callback in file.roundEndCleanupCallbacks )
		callback()

	SetPlayerDeathsHidden( false )
}

void function UpdateGameWonThisFrameNextFrame()
{
	WaitFrame()
	file.gameWonThisFrame = false
	file.hasKillForGameWonThisFrame = false
}

struct TeamScoreStruct
{
	int team
	int score
}

int function GetWinningTeamWithFFASupport( int ffaTeamPlace = 1 )
{
	if ( !IsFFAGame() )
		return GameScore_GetWinningTeam()
	else
	{
		// custom logic for calculating ffa winner as GameScore_GetWinningTeam doesn't handle this
		int winningTeam = TEAM_UNASSIGNED
		int winningScore = 0
		array<TeamScoreStruct> teamScoreValues

		foreach ( entity player in GetPlayerArray() )
		{
			int playerTeam = player.GetTeam()
			int currentScore = GameRules_GetTeamScore( playerTeam )

			if ( currentScore == winningScore )
				winningTeam = TEAM_UNASSIGNED // if 2 teams are equal, return TEAM_UNASSIGNED
			else if ( currentScore > winningScore )
			{
				winningTeam = playerTeam
				winningScore = currentScore
			}

			TeamScoreStruct teamStruct
			teamStruct.team = playerTeam
			teamStruct.score = currentScore
			teamScoreValues.append( teamStruct )
		}

		if ( winningTeam == TEAM_UNASSIGNED )
			return TEAM_UNASSIGNED

		teamScoreValues.sort( CompareTeamScore )
		if ( teamScoreValues.len() >= ffaTeamPlace )
			return teamScoreValues[ ffaTeamPlace - 1 ].team
		else
			return TEAM_UNASSIGNED
	}

	unreachable
}

int function CompareTeamScore( TeamScoreStruct team1, TeamScoreStruct team2 )
{
	if ( team1.score > team2.score )
		return -1
	else if ( team1.score < team2.score )
		return 1

	return 0
}

float function GameState_GetTimeLimitOverride()
{
	return 100
}

bool function IsRoundBasedGameOver()
{
	return false
}

bool function ShouldRunEvac()
{
	return true
}

void function GiveTitanToPlayer( entity player )
{

}

float function GetTimeLimit_ForGameMode()
{
	string mode = GameRules_GetGameMode()
	string playlistString = "timelimit"

	// default to 10 mins, because that seems reasonable
	return GetCurrentPlaylistVarFloat( playlistString, 10 )
}

bool function GameState_IsTimerBased()
{
	return file.timerBased
}

bool function GameState_IsSwitchSidesBased()
{
	return file.switchSidesBased
}

bool function GameState_HasSwitchedSides()
{
	return file.hasSwitchedSides
}

void function DialoguePlayNormal()
{
	svGlobal.levelEnt.EndSignal( "GameStateChanged" )

	const float DIALOGUE_INTERVAL = 181 // play a faction dialogue every 180 + 1s to prevent playing together with winner dialogue

	while ( GetGameState() == eGameState.Playing )
	{
		PlayScoreEventFactionDialogue( "winningLarge", "losingLarge", "winning", "losing", "winningClose", "losingClose" )
		wait DIALOGUE_INTERVAL
	}
}

void function DialoguePlayWinnerDetermined()
{
	if ( IsRoundBased() )
	{
		int roundWinningTeam = GetWinningTeamWithFFASupport()
		if ( roundWinningTeam <= TEAM_UNASSIGNED || GameRules_GetTeamScore( roundWinningTeam ) < GameMode_GetRoundScoreLimit( GAMETYPE ) )
			return
	}

	if ( ( file.enteredSuddenDeath && !IsFFAGame() ) || ( !RespawnsEnabled() && !IsFFAGame() ) )
	{
		int winningTeam = TEAM_UNASSIGNED
		if ( GetPlayerArrayOfTeam_Alive( TEAM_MILITIA ).len() > GetPlayerArrayOfTeam_Alive( TEAM_IMC ).len() )
			winningTeam = TEAM_MILITIA
		else if ( GetPlayerArrayOfTeam_Alive( TEAM_MILITIA ).len() < GetPlayerArrayOfTeam_Alive( TEAM_IMC ).len() )
			winningTeam = TEAM_IMC

		if ( winningTeam > TEAM_UNASSIGNED )
		{
			PlayFactionDialogueToTeam( "scoring_won", winningTeam )
			PlayFactionDialogueToTeam( "scoring_lost", GetOtherTeam( winningTeam ) )
		}
		return
	}

	PlayScoreEventFactionDialogue( "wonMercy", "lostMercy", "won", "lost", "wonClose", "lostClose", "tied" )
}

void function PlayScoreEventFactionDialogue( string winningLarge, string losingLarge, string winning, string losing, string winningClose, string losingClose, string tied = "" )
{
	int totalScore = IsRoundBased() ? GameMode_GetRoundScoreLimit( GAMETYPE ) : GameMode_GetScoreLimit( GAMETYPE )

	if ( IsFFAGame() )
	{
		int winningTeam = GetWinningTeamWithFFASupport()
		if ( winningTeam > TEAM_UNASSIGNED )
		{
			int winningTeamScore = GameRules_GetTeamScore( winningTeam )

			foreach ( entity player in GetPlayerArray() )
			{
				int playerTeam = player.GetTeam()
				int scoreDiffer = -1
				if ( playerTeam == winningTeam )
				{
					int secondTeam = GetWinningTeamWithFFASupport( 2 )
					if ( secondTeam == TEAM_UNASSIGNED || secondTeam == winningTeam )
						continue
					int secondTeamScore = GameRules_GetTeamScore( secondTeam )
					scoreDiffer = winningTeamScore - secondTeamScore
				}
				else
				{
					int playerTeamScore = GameRules_GetTeamScore( playerTeam )
					scoreDiffer = winningTeamScore - playerTeamScore
				}

				if ( scoreDiffer < 0 )
					continue

				string dialogue = ""
				if ( playerTeam == winningTeam )
				{
					if ( scoreDiffer >= totalScore * 0.4 )
						dialogue = "scoring_" + winningLarge
					else if ( scoreDiffer <= totalScore * 0.1 )
						dialogue = "scoring_" + winningClose
					else
						dialogue = "scoring_" + winning
				}
				else
				{
					if ( scoreDiffer >= totalScore * 0.4 )
						dialogue = "scoring_" + losingLarge
					else if ( scoreDiffer <= totalScore * 0.1 )
						dialogue = "scoring_" + losingClose
					else
						dialogue = "scoring_" + losing
				}

				if ( dialogue != "" )
					PlayFactionDialogueToTeam( dialogue, playerTeam )
			}
		}
		else if ( tied != "" )
		{
			foreach ( entity player in GetPlayerArray() )
				PlayFactionDialogueToPlayer( "scoring_" + tied, player )
		}
	}
	else
	{
		int mltScore = IsRoundBased() ? GameRules_GetTeamScore2( TEAM_MILITIA ) : GameRules_GetTeamScore( TEAM_MILITIA )
		int imcScore = IsRoundBased() ? GameRules_GetTeamScore2( TEAM_IMC ) : GameRules_GetTeamScore( TEAM_IMC )

		if ( mltScore == imcScore )
		{
			if ( tied != "" )
			{
				PlayFactionDialogueToTeam( "scoring_" + tied, TEAM_IMC )
				PlayFactionDialogueToTeam( "scoring_" + tied, TEAM_MILITIA )
			}
			return
		}

		int winningTeam = mltScore > imcScore ? TEAM_MILITIA : TEAM_IMC
		int losingTeam = mltScore > imcScore ? TEAM_IMC : TEAM_MILITIA
		int winningTeamScore = mltScore > imcScore ? mltScore : imcScore
		int losingTeamScore = mltScore > imcScore ? imcScore : mltScore

		if ( winningTeamScore - losingTeamScore >= totalScore * 0.4 )
		{
			PlayFactionDialogueToTeam( "scoring_" + winningLarge, winningTeam )
			PlayFactionDialogueToTeam( "scoring_" + losingLarge, losingTeam )
		}
		else if ( winningTeamScore - losingTeamScore <= totalScore * 0.1 )
		{
			PlayFactionDialogueToTeam( "scoring_" + winningClose, winningTeam )
			PlayFactionDialogueToTeam( "scoring_" + losingClose, losingTeam )
		}
		else
		{
			PlayFactionDialogueToTeam( "scoring_" + winning, winningTeam )
			PlayFactionDialogueToTeam( "scoring_" + losing, losingTeam )
		}
	}
}
