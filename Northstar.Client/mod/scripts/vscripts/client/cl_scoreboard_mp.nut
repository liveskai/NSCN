untyped

global const SCOREBOARD_LOCAL_PLAYER_COLOR = <LOCAL_R / 255.0, LOCAL_G / 255.0, LOCAL_B / 255.0>
global const SCOREBOARD_PARTY_COLOR = <PARTY_R / 255.0, PARTY_G / 255.0, PARTY_B / 255.0>
const SCOREBOARD_FRIENDLY_COLOR = <FRIENDLY_R / 255.0, FRIENDLY_G / 255.0, FRIENDLY_B / 255.0>
const SCOREBOARD_FRIENDLY_SELECTED_COLOR = <0.6640625, 0.7578125, 0.85546875>
const SCOREBOARD_ENEMY_COLOR = <ENEMY_R / 255.0, ENEMY_G / 255.0, ENEMY_B / 255.0>
const SCOREBOARD_ENEMY_SELECTED_COLOR = <1.0, 0.7019, 0.592>
const SCOREBOARD_DEAD_FONT_COLOR = <0.7, 0.7, 0.7>
const SCOREBOARD_FFA_COLOR = <0.5, 0.5, 0.5>
const SCOREBOARD_BG_ALPHA = 0.35
const SCOREBOARD_EMPTY_COLOR = <0.0, 0.0, 0.0>
const SCOREBOARD_EMPTY_BG_ALPHA = 0.35

const SCOREBOARD_TITLE_WIDTH = 513
const SCOREBOARD_TITLE_HEIGHT = 50
const SCOREBOARD_SUBTITLE_HEIGHT = 35
const SCOREBOARD_DESC_HEIGHT = 80
const SCOREBOARD_FOOTER_WIDTH = 513
const SCOREBOARD_FOOTER_HEIGHT = 35
const SCOREBOARD_FOOTER_GAP = 36
const SCOREBOARD_TEAM_LOGO_OFFSET = 24
const SCOREBOARD_TEAM_LOGO_X = 114
const SCOREBOARD_TEAM_LOGO_HEIGHT = 64
const SCOREBOARD_PLAYER_ROW_X = 153
const SCOREBOARD_PLAYER_ROW_OFFSET = 12
const SCOREBOARD_PLAYER_ROW_HEIGHT = 35
const SCOREBOARD_PLAYER_ROW_SPACING = 2
const SCOREBOARD_SCORE_HEADER_HEIGHT = 135
const SCOREBOARD_ROW_WIDTH = 780
const SCOREBOARD_TOP_MARGIN = 36
const SCOREBOARD_BOTTOM_MARGIN = 36
const SCOREBOARD_MAX_HEIGHT = 1008 // 1080 - 36 - 36

const int MAX_TEAM_SLOTS = 32
const int MAX_SINGLE_TEAM_SLOTS = 64
const int SCOREBOARD_SINGLE_COL_TEAM_LIMIT = 16
const int SCOREBOARD_SINGLE_COL_TOTAL_LIMIT = 32
const int SCOREBOARD_TWO_COL_GAP = 48

const int ELO_ROSTER_STATUS_UNKNOWN = 0
const int ELO_ROSTER_STATUS_RATED = 1
const int ELO_ROSTER_STATUS_UNRATED = 2
const int ELO_ROSTER_STATUS_ERROR = 3

const int ELO_MATCH_STATE_IDLE = 0
const int ELO_MATCH_STATE_PENDING = 1
const int ELO_MATCH_STATE_RATED = 2
const int ELO_MATCH_STATE_UNRATED = 3
const int ELO_MATCH_STATE_ERROR = 4

const int MIC_STATE_NO_MIC = 0
const int MIC_STATE_HAS_MIC = 1
const int MIC_STATE_TALKING = 2
const int MIC_STATE_PARTY_HAS_MIC = 3
const int MIC_STATE_PARTY_TALKING = 4
const int MIC_STATE_MUTED = 5

global function ClScoreboardMp_Init
global function ClScoreboardMp_GetGameTypeDescElem
global function ScoreboardFocus
global function ScoreboardLoseFocus
global function ScoreboardSelectPrevPlayer
global function ScoreboardSelectNextPlayer
global function GetScoreBoardFooterRui
global function SetScoreboardUpdateCallback

struct ScoreboardLayout
{
	int winningSlots = 6
	int losingSlots = 6
	float scale = 1.0
	int scoreboardYOffset = -102
	bool twoColumn = false
}

struct {
	bool hasFocus = false
	var selectedPlayer
	var prevPlayer
	var nextPlayer

	var scoreboardBg
	var scoreboard
	var background

	array<var> scoreboardOverlays
	array<var> scoreboardElems

	table header = {
		background = null
		gametypeAndMap = null
		gametypeDesc = null
		scoreHeader = null
		scoreHeader2 = null
	}

	var footer
	var pingText

	table myTeamElems
	table enemyTeamElems

	table highlightColumns

	var nameEndColumn

	array<var> myTeamPlayerElems
	array<var> enemyTeamPlayerElems
	array<var> singleTeamPlayerElems

	var scoreboardRUI

	int baseRowWidth = 0
	int initialScreenH = 0

	void functionref(entity,var) scoreboardUpdateCallback
} file

function ClScoreboardMp_Init()
{
	clGlobal.initScoreboardFunc = InitScoreboardMP
	clGlobal.showScoreboardFunc = ShowScoreboardMP
	clGlobal.hideScoreboardFunc = HideScoreboardMP
	clGlobal.scoreboardInputFunc = ScoreboardInputMP

	RegisterConCommandTriggeredCallback( "scoreboard_focus", ScoreboardFocus )
	RegisterConCommandTriggeredCallback( "scoreboard_toggle_focus", ScoreboardToggleFocus )
}

int function Scoreboard_ClampInt( int val, int lo, int hi )
{
	if ( val < lo )
		return lo
	if ( val > hi )
		return hi
	return val
}

bool function Scoreboard_ShouldShowEloColumn()
{
	return NSIsInMatchmadeMatch() && NSIsRatedGameMode( GAMETYPE )
}

void function ScoreboardFocus( entity player )
{
	if ( !clGlobal.showingScoreboard )
	{
		return
	}

	EmitSoundOnEntity( player, "menu_click" )
	file.hasFocus = true

	file.selectedPlayer = GetLocalClientPlayer()
	SetScoreboardPlayer( file.selectedPlayer )
	RuiSetGameTime( Hud_GetRui( file.footer ), "startFadeTime", -1.0 )

	string text = Localize( "#LEFT_SCOREBOARD_EXIT" ) + "   " + Localize( "#X_BUTTON_MUTE" )
	#if PC_PROG
		if ( Origin_IsOverlayAvailable() )
			text = text + "   " + Localize( "#Y_BUTTON_VIEW_PROFILE" )
	#else
		text = text + "   " + Localize( "#Y_BUTTON_VIEW_PROFILE" )
	#endif

	RuiSetString( Hud_GetRui( file.footer ), "footerText", text )
}

void function ScoreboardLoseFocus( entity player )
{
	if ( !clGlobal.showingScoreboard )
		return

	EmitSoundOnEntity( player, "menu_click" )
	file.hasFocus = false
	file.selectedPlayer = null
	SetScoreboardPlayer( null )

	RuiSetString( Hud_GetRui( file.footer ), "footerText", "" )
}

void function ScoreboardToggleFocus( entity player )
{
	if ( file.hasFocus )
		ScoreboardLoseFocus( player )
	else
		ScoreboardFocus( player )
}

int function GetEnemyScoreboardTeam()
{
	int myTeam = GetLocalClientPlayer().GetTeam()
	if ( UseSingleTeamScoreboard() )
		return myTeam == TEAM_UNASSIGNED ? -1 : TEAM_UNASSIGNED
	if ( myTeam != TEAM_IMC && myTeam != TEAM_MILITIA )
		return TEAM_IMC
	return GetEnemyTeam( myTeam )
}

int function GetScoreboardDisplaySlotCount()
{
	if ( UseSingleTeamScoreboard() )
	{
		int rawValue = GetCurrentPlaylistVarInt( "max_players", 8 )
		return Scoreboard_ClampInt( rawValue, 1, MAX_SINGLE_TEAM_SLOTS )
	}

	int rawValue = expect int( level.maxTeamSize )
	return Scoreboard_ClampInt( rawValue, 1, MAX_TEAM_SLOTS )
}

table function Scoreboard_GetTeamElems( int team, int myTeam )
{
	return ( team == myTeam ) ? file.myTeamElems : file.enemyTeamElems
}

array<var> function Scoreboard_GetPlayerElems( bool singleTeam, int team, int myTeam )
{
	if ( singleTeam )
		return file.singleTeamPlayerElems
	return ( team == myTeam ) ? file.myTeamPlayerElems : file.enemyTeamPlayerElems
}

float function Scoreboard_ComputeBaseScaleX( float resMultX, float resMultY )
{
	if ( file.baseRowWidth > 0 && file.initialScreenH > 0 )
		return ( float( file.baseRowWidth ) / float( SCOREBOARD_ROW_WIDTH ) ) * ( resMultY * 1080.0 / float( file.initialScreenH ) )
	return resMultX
}

void function InitScoreboardMP()
{
	entity localPlayer = GetLocalClientPlayer()

	string mapName = GetMapDisplayName( GetMapName() )

	local scoreboard = HudElement( "Scoreboard" )
	file.scoreboard = scoreboard

	file.header.gametypeAndMap = HudElement( "ScoreboardGametypeAndMap", scoreboard )
	RuiSetString( Hud_GetRui( file.header.gametypeAndMap ), "gameType", GAMETYPE_TEXT[ GAMETYPE ] )
	RuiSetString( Hud_GetRui( file.header.gametypeAndMap ), "mapName", mapName )
	file.header.gametypeDesc = HudElement( "ScoreboardHeaderGametypeDesc", scoreboard )
	RuiSetString( Hud_GetRui( file.header.gametypeDesc ), "desc", GAMEDESC_CURRENT )
	file.header.scoreHeader = HudElement( "ScoreboardScoreHeader", scoreboard )
	file.header.scoreHeader2 = HudElement( "ScoreboardScoreHeader2", scoreboard )
	file.header.scoreHeader2.Hide()
	file.baseRowWidth = expect int( file.header.scoreHeader.GetWidth() )
	file.initialScreenH = expect int( Hud.GetScreenSize()[1] )

	file.footer = HudElement( "ScoreboardGamepadFooter", scoreboard )
	file.pingText = HudElement( "ScoreboardPingText", scoreboard )

	file.myTeamElems = {
		logo = HudElement( "ScoreboardMyTeamLogo", scoreboard )
		score = HudElement( "ScoreboardMyTeamScore", scoreboard )
	}

	file.enemyTeamElems = {
		logo = HudElement( "ScoreboardEnemyTeamLogo", scoreboard )
		score = HudElement( "ScoreboardEnemyTeamScore", scoreboard )
	}

	if ( !UseSingleTeamScoreboard() )
	{
		string myFaction = GetFactionChoice( localPlayer )
		try
		{
			ItemDisplayData myDisplayData = GetItemDisplayData( myFaction )
			asset myFactionLogo = myDisplayData.image
			RuiSetImage( Hud_GetRui( file.myTeamElems.logo ), "logo", myFactionLogo )
		}
		catch ( ex )
		{
		}
	}

	file.scoreboardElems.append( file.header.gametypeAndMap )
	file.scoreboardElems.append( file.header.gametypeDesc )
	file.scoreboardElems.append( file.header.scoreHeader )
	file.scoreboardElems.append( file.header.scoreHeader2 )
	file.scoreboardElems.append( file.footer )
	file.scoreboardElems.append( file.pingText )
	file.scoreboardElems.append( file.myTeamElems.logo )
	file.scoreboardElems.append( file.myTeamElems.score )
	file.scoreboardElems.append( file.enemyTeamElems.logo )
	file.scoreboardElems.append( file.enemyTeamElems.score )

	file.myTeamPlayerElems.clear()
	file.enemyTeamPlayerElems.clear()
	file.singleTeamPlayerElems.clear()

	for ( int elem = 0; elem < MAX_TEAM_SLOTS; elem++ )
	{
		local elemNum = string( elem )

		local myTable = {}
		myTable.background <- HudElement( "ScoreboardTeammateBackground" + elemNum, scoreboard )
		myTable.background.Hide()
		file.scoreboardElems.append( myTable.background )
		file.myTeamPlayerElems.append( myTable )
	}

	for ( int elem = 0; elem < MAX_TEAM_SLOTS; elem++ )
	{
		local elemNum = string( elem )

		local enemyTable = {}
		enemyTable.background <- HudElement( "ScoreboardOpponentBackground" + elemNum, scoreboard )
		enemyTable.background.Hide()
		file.scoreboardElems.append( enemyTable.background )
		file.enemyTeamPlayerElems.append( enemyTable )
	}

	// In FFA / single-team modes, reuse OpponentBackground0..31 as right-column slots 32..63
	// so up to 64 players render in two side-by-side 32-row columns regardless of localPlayer.GetTeam().
	foreach ( elemTable in file.myTeamPlayerElems )
		file.singleTeamPlayerElems.append( elemTable )
	foreach ( elemTable in file.enemyTeamPlayerElems )
		file.singleTeamPlayerElems.append( elemTable )

	file.header.gametypeAndMap.Show()
	file.header.gametypeDesc.Show()

	if ( UseSingleTeamScoreboard() )
	{
		file.myTeamElems.logo.Hide()
		file.myTeamElems.score.Hide()
		file.enemyTeamElems.logo.Hide()
		file.enemyTeamElems.score.Hide()
	}
	else
	{
		file.myTeamElems.logo.Show()
		file.myTeamElems.score.Show()
		file.enemyTeamElems.logo.Show()
		file.enemyTeamElems.score.Show()
	}
}

ScoreboardLayout function Scoreboard_ComputeLayout( bool singleTeam, int winningSlots, int losingSlots, float virtualScreenW = 1920.0 )
{
	ScoreboardLayout layout

	int headerH = SCOREBOARD_TITLE_HEIGHT + SCOREBOARD_DESC_HEIGHT
	int topGap = SCOREBOARD_SUBTITLE_HEIGHT + SCOREBOARD_TEAM_LOGO_OFFSET // 59 -> 59 + 64 + 12 == 135 (ScoreHeader height)
	int footerBlockH = SCOREBOARD_FOOTER_GAP + SCOREBOARD_FOOTER_HEIGHT

	int rawTotalH
	if ( singleTeam )
	{
		layout.winningSlots = Scoreboard_ClampInt( winningSlots, 1, MAX_SINGLE_TEAM_SLOTS )
		layout.losingSlots = 0
		layout.twoColumn = ( layout.winningSlots > SCOREBOARD_SINGLE_COL_TOTAL_LIMIT )
		int colRows = layout.twoColumn ? minint( MAX_TEAM_SLOTS, layout.winningSlots ) : layout.winningSlots
		int rowsH = colRows * SCOREBOARD_PLAYER_ROW_HEIGHT + maxint( 0, colRows - 1 ) * SCOREBOARD_PLAYER_ROW_SPACING
		rawTotalH = headerH + SCOREBOARD_SCORE_HEADER_HEIGHT + rowsH + footerBlockH
	}
	else
	{
		layout.winningSlots = Scoreboard_ClampInt( winningSlots, 1, MAX_TEAM_SLOTS )
		layout.losingSlots = Scoreboard_ClampInt( losingSlots, 1, MAX_TEAM_SLOTS )
		layout.twoColumn = ( layout.winningSlots > SCOREBOARD_SINGLE_COL_TEAM_LIMIT
			|| layout.losingSlots > SCOREBOARD_SINGLE_COL_TEAM_LIMIT
			|| ( layout.winningSlots + layout.losingSlots ) > SCOREBOARD_SINGLE_COL_TOTAL_LIMIT )

		int teamChrome = SCOREBOARD_TEAM_LOGO_HEIGHT + SCOREBOARD_PLAYER_ROW_OFFSET
		if ( layout.twoColumn )
		{
			int maxColRows = maxint( layout.winningSlots, layout.losingSlots )
			int colRowsH = maxColRows * SCOREBOARD_PLAYER_ROW_HEIGHT + maxint( 0, maxColRows - 1 ) * SCOREBOARD_PLAYER_ROW_SPACING
			rawTotalH = headerH + topGap + teamChrome + colRowsH + footerBlockH
		}
		else
		{
			int winRowsH = layout.winningSlots * SCOREBOARD_PLAYER_ROW_HEIGHT + maxint( 0, layout.winningSlots - 1 ) * SCOREBOARD_PLAYER_ROW_SPACING
			int loseRowsH = layout.losingSlots * SCOREBOARD_PLAYER_ROW_HEIGHT + maxint( 0, layout.losingSlots - 1 ) * SCOREBOARD_PLAYER_ROW_SPACING
			rawTotalH = headerH + topGap + teamChrome + winRowsH + SCOREBOARD_TEAM_LOGO_OFFSET + teamChrome + loseRowsH + footerBlockH
		}
	}

	// Uniformly scale the entire scoreboard whenever total height exceeds the 1080p safe budget.
	// In 2-column mode (>32 players / >16 per team), 32+32 fits comfortably around scale ~0.66.
	layout.scale = 1.0
	if ( rawTotalH > SCOREBOARD_MAX_HEIGHT )
		layout.scale = max( 0.45, float( SCOREBOARD_MAX_HEIGHT ) / float( rawTotalH ) )

	if ( layout.twoColumn )
	{
		float maxWidthBudget = max( 640.0, virtualScreenW - 192.0 )
		float rawTwoColW = float( SCOREBOARD_ROW_WIDTH * 2 + SCOREBOARD_TWO_COL_GAP )
		if ( rawTwoColW * layout.scale > maxWidthBudget )
			layout.scale = max( 0.45, maxWidthBudget / rawTwoColW )
	}

	int scaledTotalH = int( float( rawTotalH ) * layout.scale + 0.5 )
	int yTop = ( 1080 - scaledTotalH ) / 2
	if ( yTop < SCOREBOARD_TOP_MARGIN )
		yTop = SCOREBOARD_TOP_MARGIN
	layout.scoreboardYOffset = -yTop

	return layout
}

void function Scoreboard_ApplyLayout(
	ScoreboardLayout layout,
	bool singleTeam,
	int myTeam,
	int enemyTeam,
	int winningTeam,
	int losingTeam,
	table<int, int> teamActiveSlots,
	float resMultX,
	float resMultY )
{
	float baseScaleX = Scoreboard_ComputeBaseScaleX( resMultX, resMultY )
	float scaleX = baseScaleX * layout.scale
	float scaleY = resMultY * layout.scale

	int titleW = maxint( 1, int( float( SCOREBOARD_TITLE_WIDTH ) * scaleX + 0.5 ) )
	int titleH = maxint( 1, int( float( SCOREBOARD_TITLE_HEIGHT ) * scaleY + 0.5 ) )
	int descH = maxint( 1, int( float( SCOREBOARD_DESC_HEIGHT ) * scaleY + 0.5 ) )
	int rowW = maxint( 1, int( float( SCOREBOARD_ROW_WIDTH ) * scaleX + 0.5 ) )
	int rowH = maxint( 1, int( float( SCOREBOARD_PLAYER_ROW_HEIGHT ) * scaleY + 0.5 ) )
	int rowSpacingPx = maxint( 1, int( float( SCOREBOARD_PLAYER_ROW_SPACING ) * scaleY + 0.5 ) )
	int scoreHeaderH = maxint( 1, int( float( SCOREBOARD_SCORE_HEADER_HEIGHT ) * scaleY + 0.5 ) )
	int logoW = maxint( 1, int( float( SCOREBOARD_TEAM_LOGO_HEIGHT ) * scaleX + 0.5 ) )
	int logoH = maxint( 1, int( float( SCOREBOARD_TEAM_LOGO_HEIGHT ) * scaleY + 0.5 ) )
	int scoreW = maxint( 1, int( float( SCOREBOARD_TEAM_LOGO_HEIGHT * 2 ) * scaleX + 0.5 ) )
	int rowOffsetPx = maxint( 1, int( float( SCOREBOARD_PLAYER_ROW_OFFSET ) * scaleY + 0.5 ) )
	int betweenTeamsPx = maxint( 1, int( float( SCOREBOARD_TEAM_LOGO_OFFSET ) * scaleY + 0.5 ) )
	int footerGapPx = maxint( 1, int( float( SCOREBOARD_FOOTER_GAP ) * scaleY + 0.5 ) )
	int footerH = maxint( 1, int( float( SCOREBOARD_FOOTER_HEIGHT ) * scaleY + 0.5 ) )

	// Exact pixel alignment: logoX + bg0X == rowW - titleW so rows stay flush under ScoreboardScoreHeader.
	int overhangPx = rowW - titleW
	int logoX = int( float( SCOREBOARD_TEAM_LOGO_X ) * scaleX + 0.5 )
	int bg0X = overhangPx - logoX

	// Exact vertical alignment: topGapPx + logoH + rowOffsetPx == scoreHeaderH so row 0 starts
	// cleanly flush below ScoreboardScoreHeader's column legends at every scale.
	int topGapPx = scoreHeaderH - logoH - rowOffsetPx

	int rightMarginPx = -int( 96.0 * baseScaleX + 0.5 )

	file.header.gametypeAndMap.SetSize( titleW, titleH )
	file.header.gametypeAndMap.SetX( rightMarginPx )
	file.header.gametypeAndMap.SetY( int( float( layout.scoreboardYOffset ) * resMultY ) )

	file.header.gametypeDesc.SetSize( titleW, descH )

	file.header.scoreHeader.SetSize( rowW, scoreHeaderH )
	file.header.scoreHeader.SetX( 0 )
	file.header.scoreHeader.SetY( 0 )

	int colGapPx = maxint( 8, int( float( SCOREBOARD_TWO_COL_GAP ) * scaleX + 0.5 ) )
	int leftShiftPx = rowW + colGapPx

	if ( layout.twoColumn )
	{
		file.header.scoreHeader2.SetSize( rowW, scoreHeaderH )
		file.header.scoreHeader2.SetX( leftShiftPx )
		file.header.scoreHeader2.SetY( 0 )
		file.header.scoreHeader2.Show()
	}
	else
	{
		file.header.scoreHeader2.Hide()
	}

	int footerYPx

	if ( !singleTeam )
	{
		table winTeamElems = Scoreboard_GetTeamElems( winningTeam, myTeam )
		table loseTeamElems = Scoreboard_GetTeamElems( losingTeam, myTeam )

		if ( layout.twoColumn )
		{
			int maxColRows = maxint( layout.winningSlots, layout.losingSlots )
			int maxRowsPx = maxColRows * rowH + maxint( 0, maxColRows - 1 ) * rowSpacingPx
			footerYPx = topGapPx + logoH + rowOffsetPx + maxRowsPx + footerGapPx

			// Left column: winning team (under ScoreboardScoreHeader2). Right column: losing team (under ScoreboardScoreHeader).
			winTeamElems.logo.SetSize( logoW, logoH )
			winTeamElems.score.SetSize( scoreW, logoH )
			winTeamElems.logo.SetX( logoX + leftShiftPx )
			winTeamElems.logo.SetY( topGapPx )
			winTeamElems.logo.Show()
			winTeamElems.score.Show()

			loseTeamElems.logo.SetSize( logoW, logoH )
			loseTeamElems.score.SetSize( scoreW, logoH )
			loseTeamElems.logo.SetX( logoX )
			loseTeamElems.logo.SetY( topGapPx )
			loseTeamElems.logo.Show()
			loseTeamElems.score.Show()
		}
		else
		{
			int winRowsPx = layout.winningSlots * rowH + maxint( 0, layout.winningSlots - 1 ) * rowSpacingPx
			int loseRowsPx = layout.losingSlots * rowH + maxint( 0, layout.losingSlots - 1 ) * rowSpacingPx
			int winningBlockPx = logoH + rowOffsetPx + winRowsPx
			int losingTeamYPx = topGapPx + winningBlockPx + betweenTeamsPx
			int losingBlockPx = logoH + rowOffsetPx + loseRowsPx
			footerYPx = losingTeamYPx + losingBlockPx + footerGapPx

			winTeamElems.logo.SetSize( logoW, logoH )
			winTeamElems.score.SetSize( scoreW, logoH )
			winTeamElems.logo.SetX( logoX )
			winTeamElems.logo.SetY( topGapPx )
			winTeamElems.logo.Show()
			winTeamElems.score.Show()

			loseTeamElems.logo.SetSize( logoW, logoH )
			loseTeamElems.score.SetSize( scoreW, logoH )
			loseTeamElems.logo.SetX( logoX )
			loseTeamElems.logo.SetY( losingTeamYPx )
			loseTeamElems.logo.Show()
			loseTeamElems.score.Show()
		}
	}
	else
	{
		if ( layout.twoColumn )
		{
			int maxColRows = minint( MAX_TEAM_SLOTS, layout.winningSlots )
			int maxRowsPx = maxColRows * rowH + maxint( 0, maxColRows - 1 ) * rowSpacingPx
			footerYPx = scoreHeaderH + maxRowsPx + footerGapPx

			// Left column anchor (slots 0..31 under ScoreboardScoreHeader2) and right column anchor (slots 32..63 under ScoreboardScoreHeader).
			file.myTeamElems.logo.SetSize( logoW, logoH )
			file.myTeamElems.logo.SetX( logoX + leftShiftPx )
			file.myTeamElems.logo.SetY( topGapPx )

			file.enemyTeamElems.logo.SetSize( logoW, logoH )
			file.enemyTeamElems.logo.SetX( logoX )
			file.enemyTeamElems.logo.SetY( topGapPx )
		}
		else
		{
			int winRowsPx = layout.winningSlots * rowH + maxint( 0, layout.winningSlots - 1 ) * rowSpacingPx
			footerYPx = scoreHeaderH + winRowsPx + footerGapPx

			file.myTeamElems.logo.SetSize( logoW, logoH )
			file.myTeamElems.logo.SetX( logoX )
			file.myTeamElems.logo.SetY( topGapPx )
		}

		file.myTeamElems.logo.Hide()
		file.myTeamElems.score.Hide()
		file.enemyTeamElems.logo.Hide()
		file.enemyTeamElems.score.Hide()
	}

	file.footer.SetSize( titleW, footerH )
	file.footer.SetY( footerYPx )
	file.pingText.SetSize( titleW, footerH )

	array<int> teams = [ myTeam ]
	if ( !singleTeam )
		teams.append( enemyTeam )
	foreach ( int team in teams )
	{
		array<var> teamRowElems = Scoreboard_GetPlayerElems( singleTeam, team, myTeam )
		int activeSlots = teamActiveSlots[team]
		int totalSlots = teamRowElems.len()

		for ( int i = 0; i < totalSlots; i++ )
		{
			var elemTable = teamRowElems[i]
			if ( i < activeSlots )
			{
				elemTable.background.SetSize( rowW, rowH )
				if ( i == 0 || ( singleTeam && i == MAX_TEAM_SLOTS ) )
				{
					elemTable.background.SetX( bg0X )
					elemTable.background.SetY( rowOffsetPx )
				}
				else
				{
					elemTable.background.SetY( rowSpacingPx )
				}
				elemTable.background.Show()
			}
			else
			{
				elemTable.background.Hide()
			}
		}
	}
}

int function Scoreboard_GetPlayerEloColumnValue( entity player, bool showDeltaMode, int matchEloState )
{
	if ( !IsValid( player ) )
		return 0

	string uid = NSGetPlayerUidByEntIndex( player.GetEntIndex() )
	if ( uid == "" )
		return 0

	if ( showDeltaMode )
	{
		if ( matchEloState == ELO_MATCH_STATE_RATED && NSMatchEloHasPlayer( uid ) )
		{
			float rawDelta = NSMatchEloGetDelta( uid )
			return int( rawDelta >= 0.0 ? rawDelta + 0.5 : rawDelta - 0.5 )
		}
		return 0
	}

	NSMatchRosterEloEnsure( GAMETYPE, uid )
	if ( NSMatchRosterEloGetStatus( uid ) == ELO_ROSTER_STATUS_RATED )
		return int( floor( NSMatchRosterEloGetElo( uid ) + 0.5 ) )

	return 0
}

array<var> function CreateScoreboardOverlays()
{
	array<var> overlays

	switch ( GAMETYPE )
	{
		case ATTRITION:
			overlays.extend( AT_CreateScoreboardOverlays() )
			break;
		default:

			break;
	}

	return overlays
}

function ScoreboardFadeIn()
{
	foreach ( elem in file.scoreboardElems )
	{
		RuiSetGameTime( Hud_GetRui( elem ), "fadeOutStartTime", RUI_BADGAMETIME )
		RuiSetGameTime( Hud_GetRui( elem ), "fadeInStartTime", Time() )
	}

	if ( file.scoreboardBg != null )
	{
		RuiSetGameTime( file.scoreboardBg, "fadeOutStartTime", RUI_BADGAMETIME )
		RuiSetGameTime( file.scoreboardBg, "fadeInStartTime", Time() )
	}
}

function ScoreboardFadeOut()
{
	foreach ( elem in file.scoreboardElems )
	{
		RuiSetGameTime( Hud_GetRui( elem ), "fadeInStartTime", RUI_BADGAMETIME )
		RuiSetGameTime( Hud_GetRui( elem ), "fadeOutStartTime", Time() )
	}

	if ( file.scoreboardBg != null )
	{
		RuiSetGameTime( file.scoreboardBg, "fadeInStartTime", RUI_BADGAMETIME )
		RuiSetGameTime( file.scoreboardBg, "fadeOutStartTime", Time() )
	}
}

void function ShowScoreboardMP()
{
	entity localPlayer = GetLocalClientPlayer()

	file.scoreboardBg = RuiCreate( $"ui/scoreboard_background.rpak", clGlobal.topoFullScreen, RUI_DRAW_HUD, 0 )
	file.scoreboardOverlays = CreateScoreboardOverlays()

	int myTeam = localPlayer.GetTeam()
	if ( myTeam != TEAM_IMC && myTeam != TEAM_MILITIA )
		myTeam = TEAM_MILITIA
	int enemyTeam = GetEnemyTeam( myTeam )

	RuiSetGameTime( Hud_GetRui( file.footer ), "startFadeTime", Time() )
	RuiSetString( Hud_GetRui( file.footer ), "footerText", Localize( "#RIGHT_SCOREBOARD_FOCUS" ) )

	EndSignal( clGlobal.signalDummy, "OnHideScoreboard" )

	int index
	var elemTable

	table<int, array<entity> > teamPlayers
	teamPlayers[myTeam] <- []
	teamPlayers[enemyTeam] <- []

	table<int, int> teamActiveSlots
	teamActiveSlots[myTeam] <- 0
	teamActiveSlots[enemyTeam] <- 0

	table playerSlotEmpty = {}
	playerSlotEmpty[myTeam] <- SCOREBOARD_MATERIAL_FRIENDLY_SLOT
	playerSlotEmpty[enemyTeam] <- SCOREBOARD_MATERIAL_ENEMY_SLOT

	table teamScore = {}
	teamScore[myTeam] <- []
	teamScore[enemyTeam] <- []

	int winningTeam
	int losingTeam
	IntFromEntityCompare compareFunc = GetScoreboardCompareFunc()

	file.scoreboard.Show()
	ScoreboardFadeIn()

	bool firstUpdate = true

	string myFaction
	string lastMyFaction
	string enemyFaction
	string lastEnemyFaction

	int lastLayoutWinningTeam = -1
	int lastLayoutWinningSlots = -1
	int lastLayoutLosingSlots = -1
	int lastScreenW = -1
	int lastScreenH = -1
	bool currentTwoColumn = false

	int lastRosterEloRev = -1
	int lastMatchEloRev = -1
	float scoreboardOpenedTime = Time()
	int lastEloCyclePhase = -1

	for ( ;; )
	{
		localPlayer = GetLocalClientPlayer()

		Assert( clGlobal.showingScoreboard )

		int nextMyTeam = localPlayer.GetTeam()
		if ( nextMyTeam != TEAM_IMC && nextMyTeam != TEAM_MILITIA )
			nextMyTeam = TEAM_MILITIA
		if ( nextMyTeam != myTeam )
		{
			myTeam = nextMyTeam
			enemyTeam = GetEnemyTeam( myTeam )
			teamPlayers[myTeam] <- []
			teamPlayers[enemyTeam] <- []
			teamActiveSlots[myTeam] <- 0
			teamActiveSlots[enemyTeam] <- 0
			playerSlotEmpty[myTeam] <- SCOREBOARD_MATERIAL_FRIENDLY_SLOT
			playerSlotEmpty[enemyTeam] <- SCOREBOARD_MATERIAL_ENEMY_SLOT
			teamScore[myTeam] <- []
			teamScore[enemyTeam] <- []
			lastLayoutWinningTeam = -1
			lastMyFaction = ""
			lastEnemyFaction = ""
		}

		if ( file.hasFocus )
		{
			if ( !IsValid( file.selectedPlayer ) )
			{
				if ( IsValid( file.nextPlayer ) )
					file.selectedPlayer = file.nextPlayer
				else
					file.selectedPlayer = localPlayer
				SetScoreboardPlayer( file.selectedPlayer )
			}
		}

		bool singleTeam = UseSingleTeamScoreboard()
		int localTeam = localPlayer.GetTeam()
		bool showEloCol = Scoreboard_ShouldShowEloColumn()
		bool winningTeamIsFriendly = true

		if ( singleTeam )
		{
			teamPlayers[myTeam] = GetSortedPlayers( compareFunc, 0 )
			teamPlayers[enemyTeam] = []

			winningTeam = myTeam
			losingTeam = enemyTeam

			if ( teamPlayers[myTeam].len() > 0 )
			{
				winningTeamIsFriendly = ( teamPlayers[myTeam][ 0 ] == GetLocalClientPlayer() )
				RuiSetBool( Hud_GetRui( file.header.scoreHeader ), "winningTeamIsFriendly", winningTeamIsFriendly )
				RuiSetBool( Hud_GetRui( file.header.scoreHeader2 ), "winningTeamIsFriendly", winningTeamIsFriendly )
			}
		}
		else
		{
			myFaction = GetFactionChoice( localPlayer )
			if ( myFaction != lastMyFaction )
			{
				try
				{
					ItemDisplayData myDisplayData = GetItemDisplayData( myFaction )
					asset myFactionLogo = myDisplayData.image
					RuiSetImage( Hud_GetRui( file.myTeamElems.logo ), "logo", myFactionLogo )
				}
				catch ( exMyFaction )
				{
				}
			}
			lastMyFaction = myFaction

			enemyFaction = GetEnemyFaction( localPlayer )
			if ( enemyFaction != lastEnemyFaction )
			{
				try
				{
					ItemDisplayData enemyDisplayData = GetItemDisplayData( enemyFaction )
					asset enemyFactionLogo = enemyDisplayData.image
					RuiSetImage( Hud_GetRui( file.enemyTeamElems.logo ), "logo", enemyFactionLogo )
				}
				catch ( exEnemyFaction )
				{
				}
			}
			lastEnemyFaction = enemyFaction

			teamPlayers[myTeam] = GetSortedPlayers( compareFunc, myTeam )
			teamPlayers[enemyTeam] = GetSortedPlayers( compareFunc, enemyTeam )

			if ( IsRoundBased() )
			{
				teamScore[myTeam] <- GameRules_GetTeamScore2( myTeam )
				teamScore[enemyTeam] <- GameRules_GetTeamScore2( enemyTeam )
			}
			else
			{
				teamScore[myTeam] <- GameRules_GetTeamScore( myTeam )
				teamScore[enemyTeam] <- GameRules_GetTeamScore( enemyTeam )
			}

			if ( teamScore[myTeam] >= teamScore[enemyTeam] )
			{
				winningTeam = myTeam
				losingTeam = enemyTeam
				winningTeamIsFriendly = true
			}
			else
			{
				winningTeam = enemyTeam
				losingTeam = myTeam
				winningTeamIsFriendly = false
			}
		}

		if ( !singleTeam )
		{
			RuiSetInt( Hud_GetRui( Scoreboard_GetTeamElems( winningTeam, myTeam ).score ), "score", teamScore[winningTeam] )
			RuiSetInt( Hud_GetRui( Scoreboard_GetTeamElems( losingTeam, myTeam ).score ), "score", teamScore[losingTeam] )
		}

		// Compute dynamic active slot counts per team matching playlist max_players (or expanding
		// for imbalanced teams) so 10v10 / 12v12 / 16v16 / 32p FFA show all slots scaled to fit.
		if ( singleTeam )
		{
			int pendingTotal = GetTotalPendingPlayersReserved() + GetTotalPendingPlayersConnecting() + GetTotalPendingPlayersLoading()
			int rawMaxPlayers = GetCurrentPlaylistVarInt( "max_players", 8 )
			int baseFfaSlots = Scoreboard_ClampInt( rawMaxPlayers, 1, MAX_SINGLE_TEAM_SLOTS )
			int myCap = minint( MAX_SINGLE_TEAM_SLOTS, file.singleTeamPlayerElems.len() )
			teamActiveSlots[myTeam] = Scoreboard_ClampInt( maxint( baseFfaSlots, teamPlayers[myTeam].len() + pendingTotal ), 1, myCap )
			teamActiveSlots[enemyTeam] = 0
		}
		else
		{
			int pendingMy = GetTeamPendingPlayersReserved( myTeam ) + GetTeamPendingPlayersConnecting( myTeam ) + GetTeamPendingPlayersLoading( myTeam )
			int pendingEnemy = GetTeamPendingPlayersReserved( enemyTeam ) + GetTeamPendingPlayersConnecting( enemyTeam ) + GetTeamPendingPlayersLoading( enemyTeam )
			int rawMaxTeam = expect int( level.maxTeamSize )
			int baseTeamSlots = Scoreboard_ClampInt( rawMaxTeam, 1, MAX_TEAM_SLOTS )
			int myCap = minint( MAX_TEAM_SLOTS, file.myTeamPlayerElems.len() )
			int enemyCap = minint( MAX_TEAM_SLOTS, file.enemyTeamPlayerElems.len() )
			teamActiveSlots[myTeam] = Scoreboard_ClampInt( maxint( baseTeamSlots, teamPlayers[myTeam].len() + pendingMy ), 1, myCap )
			teamActiveSlots[enemyTeam] = Scoreboard_ClampInt( maxint( baseTeamSlots, teamPlayers[enemyTeam].len() + pendingEnemy ), 1, enemyCap )
		}

		int winningSlots = teamActiveSlots[winningTeam]
		int losingSlots = singleTeam ? 0 : teamActiveSlots[losingTeam]

		var screenSize = Hud.GetScreenSize()
		int screenW = expect int( screenSize[0] )
		int screenH = expect int( screenSize[1] )
		float resMultX = float( screenW ) / 1920.0
		float resMultY = float( screenH ) / 1080.0

		if ( firstUpdate
			|| winningTeam != lastLayoutWinningTeam
			|| winningSlots != lastLayoutWinningSlots
			|| losingSlots != lastLayoutLosingSlots
			|| screenW != lastScreenW
			|| screenH != lastScreenH )
		{
			float baseScaleX = Scoreboard_ComputeBaseScaleX( resMultX, resMultY )
			float virtualScreenW = ( baseScaleX > 0.0 ) ? ( float( screenW ) / baseScaleX ) : 1920.0
			ScoreboardLayout layout = Scoreboard_ComputeLayout( singleTeam, winningSlots, losingSlots, virtualScreenW )
			Scoreboard_ApplyLayout( layout, singleTeam, myTeam, enemyTeam, winningTeam, losingTeam, teamActiveSlots, resMultX, resMultY )
			currentTwoColumn = layout.twoColumn

			lastLayoutWinningTeam = winningTeam
			lastLayoutWinningSlots = winningSlots
			lastLayoutLosingSlots = losingSlots
			lastScreenW = screenW
			lastScreenH = screenH
		}

		if ( !singleTeam )
		{
			if ( currentTwoColumn )
			{
				// Left column (scoreHeader2) is winning team; right column (scoreHeader) is losing team.
				RuiSetBool( Hud_GetRui( file.header.scoreHeader2 ), "winningTeamIsFriendly", winningTeamIsFriendly )
				RuiSetBool( Hud_GetRui( file.header.scoreHeader ), "winningTeamIsFriendly", !winningTeamIsFriendly )
			}
			else
			{
				RuiSetBool( Hud_GetRui( file.header.scoreHeader ), "winningTeamIsFriendly", winningTeamIsFriendly )
			}
		}

		int matchEloState = ELO_MATCH_STATE_IDLE
		bool showDeltaMode = false
		bool eloRevisionChanged = false
		bool eloCycleShowElo = true
		bool eloCycleChanged = false
		if ( showEloCol )
		{
			int rosterRev = NSMatchRosterEloGetRevision()
			int matchEloRev = NSMatchEloGetRevision()
			eloRevisionChanged = ( rosterRev != lastRosterEloRev || matchEloRev != lastMatchEloRev )
			lastRosterEloRev = rosterRev
			lastMatchEloRev = matchEloRev

			matchEloState = NSMatchEloGetState()
			showDeltaMode = ( GetGameState() == eGameState.Postmatch && matchEloState == ELO_MATCH_STATE_RATED )

			if ( !showDeltaMode && GameMode_GetScoreboardColumnTitles( GAMETYPE ).len() >= 4 )
			{
				int cyclePhase = int( floor( max( 0.0, Time() - scoreboardOpenedTime ) / 5.0 ) ) % 2
				eloCycleShowElo = ( cyclePhase == 1 )
				eloCycleChanged = ( cyclePhase != lastEloCyclePhase )
				lastEloCyclePhase = cyclePhase
			}
		}

		array<entity> allPlayers = []
		int selectedPlayerIndex = 0
		int processed = 0

		foreach ( team, players in teamPlayers )
		{
			int teamSlotLimit = teamActiveSlots[team]
			if ( teamSlotLimit <= 0 )
				continue

			array<var> teamRowElems = Scoreboard_GetPlayerElems( singleTeam, team, myTeam )
			index = 0

			foreach ( entity player in players )
			{
				if ( index >= teamSlotLimit )
					break

				if ( !IsValid( player ) )
					continue

				elemTable = teamRowElems[index]

				var rui = Hud_GetRui( elemTable.background )
				bool playerIsAlive = IsAlive( player )
				vector rowBgColor
				float rowSelectedAlpha = 0.0
				if ( singleTeam )
				{
					if ( !playerIsAlive )
						rowBgColor = <0.5, 0.5, 0.5>
					else
						rowBgColor = player.GetTeam() == localTeam ? SCOREBOARD_FRIENDLY_COLOR : SCOREBOARD_ENEMY_COLOR

					if ( player == file.selectedPlayer )
					{
						rowSelectedAlpha = 1.0
						selectedPlayerIndex = allPlayers.len()
					}
				}
				else
				{
					if ( player == file.selectedPlayer )
					{
						if ( !playerIsAlive )
							rowBgColor = <0.5, 0.5, 0.5>
						else
							rowBgColor = team == myTeam ? SCOREBOARD_FRIENDLY_SELECTED_COLOR : SCOREBOARD_ENEMY_SELECTED_COLOR
						rowSelectedAlpha = 1.0
						selectedPlayerIndex = allPlayers.len()
					}
					else
					{
						if ( !playerIsAlive )
							rowBgColor = <0.5, 0.5, 0.5>
						else
							rowBgColor = team == myTeam ? SCOREBOARD_FRIENDLY_COLOR : SCOREBOARD_ENEMY_COLOR
					}
				}
				RuiSetFloat3( rui, "bgColor", rowBgColor )
				RuiSetFloat( rui, "selectedAlpha", rowSelectedAlpha )

				allPlayers.append( player )

				RuiSetImage( rui, "playerCard", CallsignIcon_GetSmallImage( PlayerCallsignIcon_GetActive( player ) ) )

				//-------------------
				// Update player icon
				//-------------------

				switch ( GetPilotTitanStatusForPlayer( player ) )
				{
					case ePlayerStatusType.PTS_TYPE_DEAD_READY:
					case ePlayerStatusType.PTS_TYPE_DEAD:
						RuiSetImage( rui, "playerStatus", $"rui/hud/scoreboard/status_dead" )
					break
					case ePlayerStatusType.PTS_TYPE_DEAD_PILOT_TITAN:
						RuiSetImage( rui, "playerStatus", $"rui/hud/scoreboard/status_dead_with_titan" )
					break
					case ePlayerStatusType.PTS_TYPE_ION:
					case ePlayerStatusType.PTS_TYPE_SCORCH:
					case ePlayerStatusType.PTS_TYPE_RONIN:
					case ePlayerStatusType.PTS_TYPE_TONE:
					case ePlayerStatusType.PTS_TYPE_LEGION:
					case ePlayerStatusType.PTS_TYPE_NORTHSTAR:
					case ePlayerStatusType.PTS_TYPE_VANGUARD:
						RuiSetImage( rui, "playerStatus", $"rui/hud/scoreboard/status_titan" )
					break
					case ePlayerStatusType.PTS_TYPE_PILOT_TITAN:
						RuiSetImage( rui, "playerStatus", $"rui/hud/scoreboard/status_alive_with_titan" )
					break
					case ePlayerStatusType.PTS_TYPE_EVAC:
						RuiSetImage( rui, "playerStatus", $"rui/hud/scoreboard/status_evac" )
					break
					case ePlayerStatusType.PTS_TYPE_READY:
					case ePlayerStatusType.PTS_TYPE_PILOT:
						RuiSetImage( rui, "playerStatus", $"rui/hud/scoreboard/status_pilot" )
					break
					case ePlayerStatusType.PTS_TYPE_WAVE_READY:
						RuiSetImage( rui, "playerStatus", $"rui/hud/gametype_icons/bounty_hunt/bh_green_check" )
					break
					case ePlayerStatusType.PTS_TYPE_WAVE_NOT_READY:
						RuiSetImage( rui, "playerStatus", $"rui/hud/gametype_icons/bounty_hunt/bh_grey_check" )
					break
				}

				// Update player name and color (fit to exact available width before status icon / score columns)
				var secondaryHeaderRui = null
				if ( currentTwoColumn )
					secondaryHeaderRui = Hud_GetRui( file.header.scoreHeader2 )
				float availNamePx = UpdateScoreboardForGamemode( player, rui, Hud_GetRui( file.header.scoreHeader ), showEloCol, showDeltaMode, matchEloState, eloCycleShowElo, secondaryHeaderRui )

				string name = player.GetPlayerNameWithClanTag()
				if ( player.HasBadReputation() )
					name = "* " + name

				RuiSetString( rui, "playerName", Scoreboard_FitDisplayName( name, availNamePx ) )

				vector rowTextColor
				if ( player == localPlayer )
				{
					rowTextColor = SCOREBOARD_LOCAL_PLAYER_COLOR
				}
				else
				{
					if ( !IsPrivateMatch() && IsPartyMember( player ) )
					{
						rowTextColor = SCOREBOARD_PARTY_COLOR
					}
					else
					{
						if ( playerIsAlive )
							rowTextColor = <1.0, 1.0, 1.0>
						else
							rowTextColor = SCOREBOARD_DEAD_FONT_COLOR
					}
				}
				RuiSetFloat3( rui, "textColor", rowTextColor )
				// Update MIC/Talking icon state
				if ( player.HasMic() )
				{
					if ( player.IsMuted() )
					{
						RuiSetInt( rui, "micState", MIC_STATE_MUTED )
					}
					else if ( player.InPartyChat() )
					{
						if ( player.IsTalking() )
							RuiSetInt( rui, "micState", MIC_STATE_PARTY_TALKING )
						else
							RuiSetInt( rui, "micState", MIC_STATE_PARTY_HAS_MIC )
					}
					else if ( player.IsTalking() )
					{
						RuiSetInt( rui, "micState", MIC_STATE_TALKING )
					}
					else
					{
						RuiSetInt( rui, "micState", MIC_STATE_HAS_MIC )
					}
				}
				else
				{
					RuiSetInt( rui, "micState", MIC_STATE_NO_MIC )
				}

				if ( file.scoreboardUpdateCallback != null )
					file.scoreboardUpdateCallback( player, rui )

				index++

				if ( index >= teamSlotLimit )
					break

				processed++
				if ( !firstUpdate && !eloRevisionChanged && !eloCycleChanged && ( processed % 8 ) == 0 )
					WaitFrame()
			}

			int reservedCount
			int connectingCount
			int loadingCount
			if ( singleTeam )
			{
				reservedCount = GetTotalPendingPlayersReserved()
				connectingCount = GetTotalPendingPlayersConnecting()
				loadingCount = GetTotalPendingPlayersLoading()
			}
			else
			{
				reservedCount = GetTeamPendingPlayersReserved( team )
				connectingCount = GetTeamPendingPlayersConnecting( team )
				loadingCount = GetTeamPendingPlayersLoading( team )
			}

			if ( team > 0
				&& ( !singleTeam || team == myTeam )
				)
			{
				local numDone = 0
				for ( int idx = 0; idx < (reservedCount + connectingCount + loadingCount); idx++ )
				{
					if ( index >= teamSlotLimit )
						break

					elemTable = teamRowElems[index]

					if ( numDone < loadingCount )
						RuiSetString( Hud_GetRui( elemTable.background ), "playerName", Localize( "#PENDING_PLAYER_STATUS_LOADING" ) )
					else if ( numDone < (loadingCount + connectingCount) )
						RuiSetString( Hud_GetRui( elemTable.background ), "playerName", Localize( "#PENDING_PLAYER_STATUS_CONNECTING" ) )
					else
						RuiSetString( Hud_GetRui( elemTable.background ), "playerName", Localize( "#PENDING_PLAYER_STATUS_CONNECTING" ) )

					numDone++
					index++
				}
			}

			while ( index < teamSlotLimit )
			{
				elemTable = teamRowElems[index]

				var rui = Hud_GetRui( elemTable.background )
				RuiSetString( rui, "playerName", "" )
				RuiSetInt( rui, "micState", MIC_STATE_NO_MIC )
				RuiSetImage( rui, "playerStatus", $"" )
				for( int i=0; i<6; i++ )
					RuiSetImage( rui, "extraIcon" + i, $"" )
				RuiSetFloat3( rui, "bgColor", SCOREBOARD_EMPTY_COLOR )
				RuiSetFloat( rui, "bgAlpha", SCOREBOARD_EMPTY_BG_ALPHA )
				if ( singleTeam && team != myTeam )
					RuiSetFloat( rui, "bgAlpha", 0.0 )
				RuiSetImage( rui, "playerCard", $"" )
				RuiSetInt( rui, "numScoreColumns", 0 )

				index++
			}
		}

		RuiSetInt( Hud_GetRui( file.pingText ), "ping", MyPing() )

		if ( allPlayers.len() )
		{
			file.prevPlayer = allPlayers[ (selectedPlayerIndex + allPlayers.len() - 1) % allPlayers.len() ]
			file.nextPlayer = allPlayers[ (selectedPlayerIndex + 1) % allPlayers.len() ]
		}
		else
		{
			file.prevPlayer = file.selectedPlayer
			file.nextPlayer = file.selectedPlayer
		}

		teamPlayers[myTeam].clear()
		teamPlayers[enemyTeam].clear()

		firstUpdate = false
		WaitFrame()
	}
}

int function Scoreboard_CompactDigitsFor4Col( int digits )
{
	if ( digits >= 6 )
		return 4
	if ( digits >= 4 )
		return 3
	if ( digits == 3 )
		return 2
	return 1
}

string function Scoreboard_FitDisplayName( string name, float maxPxAt1080 )
{
	int byteLen = name.len()
	if ( byteLen == 0 || maxPxAt1080 <= 40.0 )
		return name

	float totalW = 0.0
	int i = 0
	while ( i < byteLen )
	{
		int b = name[i] & 255
		int step = 1
		float cw = 11.5
		if ( b >= 128 )
		{
			if ( (b & 248) == 240 )
				step = 4
			else if ( (b & 240) == 224 )
				step = 3
			else if ( (b & 224) == 192 )
				step = 2
			cw = 21.5
		}
		else if ( b == 32 || b == 33 || b == 39 || b == 40 || b == 41 || b == 44 || b == 45 || b == 46 || b == 58 || b == 59 || b == 73 || b == 91 || b == 93 || b == 105 || b == 108 || b == 124 )
		{
			cw = 7.5
		}
		else if ( b == 35 || b == 37 || b == 64 || b == 77 || b == 87 )
		{
			cw = 14.5
		}

		totalW += cw
		i += step
	}

	if ( totalW <= maxPxAt1080 )
		return name

	float budget = maxPxAt1080 - 22.5 // reserve room for "..."
	if ( budget < 24.0 )
		budget = 24.0

	float acc = 0.0
	int cut = 0
	i = 0
	while ( i < byteLen )
	{
		int b = name[i] & 255
		int step = 1
		float cw = 11.5
		if ( b >= 128 )
		{
			if ( (b & 248) == 240 )
				step = 4
			else if ( (b & 240) == 224 )
				step = 3
			else if ( (b & 224) == 192 )
				step = 2
			cw = 21.5
		}
		else if ( b == 32 || b == 33 || b == 39 || b == 40 || b == 41 || b == 44 || b == 45 || b == 46 || b == 58 || b == 59 || b == 73 || b == 91 || b == 93 || b == 105 || b == 108 || b == 124 )
		{
			cw = 7.5
		}
		else if ( b == 35 || b == 37 || b == 64 || b == 77 || b == 87 )
		{
			cw = 14.5
		}

		if ( i + step > byteLen )
			break
		if ( acc + cw > budget )
			break
		acc += cw
		i += step
		cut = i
	}

	while ( cut > 0 && name[cut - 1] == 32 )
		cut--

	if ( cut <= 0 )
		return name
	return name.slice( 0, cut ) + "..."
}

float function UpdateScoreboardForGamemode( entity player, var rowRui, var scoreHeaderRui, bool showEloCol = false, bool showDeltaMode = false, int matchEloState = ELO_MATCH_STATE_IDLE, bool eloCycleShowElo = true, var scoreHeader2Rui = null )
{
	array<string> headers = GameMode_GetScoreboardColumnTitles( GAMETYPE )
	array<int> playerGameStats = GameMode_GetScoreboardColumnScoreTypes( GAMETYPE )
	array<int> numDigits = GameMode_GetScoreboardColumnNumDigits( GAMETYPE )

	Assert( headers.len() > 0 && headers.len() == playerGameStats.len() && headers.len() == numDigits.len() )

	int playerScore1 = 0
	int playerScore2 = 0
	int playerScore3 = 0
	int playerScore4 = 0
	int playerScore1NumDigits = 2
	int playerScore2NumDigits = 2
	int playerScore3NumDigits = 2
	int playerScore4NumDigits = 2
	string playerScore1Header
	string playerScore2Header
	string playerScore3Header
	string playerScore4Header

	int numScoreColumns = headers.len()

	switch ( numScoreColumns )
	{
		case 4:
			playerScore4Header = headers[ 3 ]
			playerScore4 = player.GetPlayerGameStat( playerGameStats[ 3 ] )
			playerScore4NumDigits = numDigits[ 3 ]

		case 3:
			playerScore3Header = headers[ 2 ]
			playerScore3 = player.GetPlayerGameStat( playerGameStats[ 2 ] )
			playerScore3NumDigits = numDigits[ 2 ]

		case 2:
			playerScore2Header = headers[ 1 ]
			playerScore2 = player.GetPlayerGameStat( playerGameStats[ 1 ] )
			playerScore2NumDigits = numDigits[ 1 ]

		case 1:
			playerScore1Header = headers[ 0 ]
			playerScore1 = player.GetPlayerGameStat( playerGameStats[ 0 ] )
			playerScore1NumDigits = numDigits[ 0 ]
	}

	if ( GAMETYPE == ATTRITION && GetGameState() >= eGameState.WinnerDetermined )
	{
		numScoreColumns = 2
		playerScore1 = player.GetPlayerGameStat( playerGameStats[ 0 ] )
		playerScore2 = player.GetPlayerGameStat( playerGameStats[ 2 ] )
		playerScore1NumDigits = numDigits[ 0 ]
		playerScore2NumDigits = numDigits[ 2 ]
		playerScore1Header = headers[ 0 ]
		playerScore2Header = headers[ 2 ]
	}

	// Integrate Elo directly as a native ScoreboardPlayer / score_header column so the tilted
	// legend, font, size, alternating shading, accent colors, and fade match vanilla 1:1.
	if ( showEloCol )
	{
		int eloVal = Scoreboard_GetPlayerEloColumnValue( player, showDeltaMode, matchEloState )
		string eloHdr = ( showDeltaMode && matchEloState == ELO_MATCH_STATE_RATED ) ? "#ELO_SB_DELTA" : "#ELO_SB_LIVE_HEADER"
		// RUI column width is 35 + 12.5 * numDigits (at 1080p); 3 digits = 72.5px, comfortably fitting 4-digit ELO (e.g. 1657) & deltas.
		int eloDigits = 3
		bool replacing4thCol = ( numScoreColumns >= 4 )

		if ( !replacing4thCol )
			numScoreColumns++

		// Compact excess padding on 4-column scoreboards so long clan-tagged player names never
		// collide with the status icon or first score column (especially in ttdm / aitdm / cp).
		if ( numScoreColumns == 4 )
		{
			playerScore1NumDigits = Scoreboard_CompactDigitsFor4Col( playerScore1NumDigits )
			playerScore2NumDigits = Scoreboard_CompactDigitsFor4Col( playerScore2NumDigits )
			playerScore3NumDigits = Scoreboard_CompactDigitsFor4Col( playerScore3NumDigits )
		}

		if ( replacing4thCol && !eloCycleShowElo )
		{
			// Alternate 5s cycle phase for 4-column modes (e.g. aitdm Grunt Kills): keep column 4
			// width locked at eloDigits so nothing shifts when toggling between ELO and Grunt Kills.
			playerScore4NumDigits = eloDigits
		}
		else
		{
			switch ( numScoreColumns )
			{
				case 2:
					playerScore2Header = eloHdr
					playerScore2 = eloVal
					playerScore2NumDigits = eloDigits
					break

				case 3:
					playerScore3Header = eloHdr
					playerScore3 = eloVal
					playerScore3NumDigits = eloDigits
					break

				default:
					playerScore4Header = eloHdr
					playerScore4 = eloVal
					playerScore4NumDigits = eloDigits
					break
			}
		}
	}

	RuiSetInt( rowRui, "numScoreColumns", numScoreColumns )
	RuiSetInt( rowRui, "playerScore1", playerScore1 )
	RuiSetInt( rowRui, "playerScore2", playerScore2 )
	RuiSetInt( rowRui, "playerScore3", playerScore3 )
	RuiSetInt( rowRui, "playerScore4", playerScore4 )
	RuiSetInt( rowRui, "playerScore1NumDigits", playerScore1NumDigits )
	RuiSetInt( rowRui, "playerScore2NumDigits", playerScore2NumDigits )
	RuiSetInt( rowRui, "playerScore3NumDigits", playerScore3NumDigits )
	RuiSetInt( rowRui, "playerScore4NumDigits", playerScore4NumDigits )
	RuiSetInt( scoreHeaderRui, "numScoreColumns", numScoreColumns )
	RuiSetString( scoreHeaderRui, "playerScore1Header", playerScore1Header )
	RuiSetString( scoreHeaderRui, "playerScore2Header", playerScore2Header )
	RuiSetString( scoreHeaderRui, "playerScore3Header", playerScore3Header )
	RuiSetString( scoreHeaderRui, "playerScore4Header", playerScore4Header )
	RuiSetInt( scoreHeaderRui, "playerScore1NumDigits", playerScore1NumDigits )
	RuiSetInt( scoreHeaderRui, "playerScore2NumDigits", playerScore2NumDigits )
	RuiSetInt( scoreHeaderRui, "playerScore3NumDigits", playerScore3NumDigits )
	RuiSetInt( scoreHeaderRui, "playerScore4NumDigits", playerScore4NumDigits )

	if ( scoreHeader2Rui != null )
	{
		RuiSetInt( scoreHeader2Rui, "numScoreColumns", numScoreColumns )
		RuiSetString( scoreHeader2Rui, "playerScore1Header", playerScore1Header )
		RuiSetString( scoreHeader2Rui, "playerScore2Header", playerScore2Header )
		RuiSetString( scoreHeader2Rui, "playerScore3Header", playerScore3Header )
		RuiSetString( scoreHeader2Rui, "playerScore4Header", playerScore4Header )
		RuiSetInt( scoreHeader2Rui, "playerScore1NumDigits", playerScore1NumDigits )
		RuiSetInt( scoreHeader2Rui, "playerScore2NumDigits", playerScore2NumDigits )
		RuiSetInt( scoreHeader2Rui, "playerScore3NumDigits", playerScore3NumDigits )
		RuiSetInt( scoreHeader2Rui, "playerScore4NumDigits", playerScore4NumDigits )
	}

	int totalDigits = 0
	if ( numScoreColumns >= 1 )
		totalDigits += playerScore1NumDigits
	if ( numScoreColumns >= 2 )
		totalDigits += playerScore2NumDigits
	if ( numScoreColumns >= 3 )
		totalDigits += playerScore3NumDigits
	if ( numScoreColumns >= 4 )
		totalDigits += playerScore4NumDigits

	float scoreColsPx = float( numScoreColumns ) * 35.0 + float( totalDigits ) * 12.5
	return max( 80.0, 513.0 - scoreColsPx - 36.0 - 10.0 )
}

void function HideScoreboardMP()
{
	ScoreboardFadeOut()
	wait( 0.1 )
	file.hasFocus = false
	file.selectedPlayer = null
	SetScoreboardPlayer( null )

	file.scoreboard.Hide()
	if ( file.scoreboardBg != null )
	{
		RuiDestroy( file.scoreboardBg )
		file.scoreboardBg = null
	}
	foreach ( overlay in file.scoreboardOverlays )
	{
		RuiDestroy( overlay )
	}
	file.scoreboardOverlays = []

	Signal( clGlobal.signalDummy, "OnHideScoreboard" )
}

function GetConnectionImage( ping )
{
	local image

	if ( ping > 150 )
		image = SCOREBOARD_MATERIAL_CONNECTION_QUALITY_1
	else if ( ping > 100 )
		image = SCOREBOARD_MATERIAL_CONNECTION_QUALITY_2
	else if ( ping > 75 )
		image = SCOREBOARD_MATERIAL_CONNECTION_QUALITY_3
	else if ( ping > 50 )
		image = SCOREBOARD_MATERIAL_CONNECTION_QUALITY_4
	else
		image = SCOREBOARD_MATERIAL_CONNECTION_QUALITY_5

	return image
}

asset function GetPlayerGenIcon( entity player )
{
	switch ( player.GetGen() )
	{
		case 1:
			return SCOREBOARD_MATERIAL_GEN1
		case 2:
			return SCOREBOARD_MATERIAL_GEN2
		case 3:
			return SCOREBOARD_MATERIAL_GEN3
		case 4:
			return SCOREBOARD_MATERIAL_GEN4
		case 5:
			return SCOREBOARD_MATERIAL_GEN5
		case 6:
			return SCOREBOARD_MATERIAL_GEN6
		case 7:
			return SCOREBOARD_MATERIAL_GEN7
		case 8:
			return SCOREBOARD_MATERIAL_GEN8
		case 9:
			return SCOREBOARD_MATERIAL_GEN9
		case 10:
			return SCOREBOARD_MATERIAL_GEN10
		default:
			Assert( 0, "GetGen( player ) did not return a value between 0 and 9" )
	}
	unreachable
}

int function GetNumTeamPlayers()
{
	if ( UseSingleTeamScoreboard() )
		return GetCurrentPlaylistVarInt( "max_players", MAX_SINGLE_TEAM_SLOTS )
	return GetCurrentPlaylistVarInt( "max_players", MAX_TEAM_SLOTS * 2 ) / 2
}

void function ScoreboardInputMP( int key )
{
	Assert( clGlobal.showingScoreboard )

	entity player = GetLocalClientPlayer()

	switch( key )
	{
		case SCOREBOARD_INPUT_SELECT_PREV:
			ScoreboardSelectPrevPlayer( player )
			break

		case SCOREBOARD_INPUT_SELECT_NEXT:
			ScoreboardSelectNextPlayer( player )
			break

		case SCOREBOARD_FOCUS:
			ScoreboardFocus( player )
			break

		case SCOREBOARD_LOSE_FOCUS:
			ScoreboardLoseFocus( player )
			break
	}
}

var function ClScoreboardMp_GetGameTypeDescElem()
{
	return file.header.gametypeDesc
}

bool function UseSingleTeamScoreboard()
{
	return ( IsFFAGame() || IsSingleTeamMode() )
}

void function ScoreboardSelectNextPlayer( entity player )
{
	EmitSoundOnEntity( player, "menu_click" )
	file.selectedPlayer = file.nextPlayer
	SetScoreboardPlayer( file.selectedPlayer )
}

void function ScoreboardSelectPrevPlayer( entity player )
{
	EmitSoundOnEntity( player, "menu_click" )
	file.selectedPlayer = file.prevPlayer
	SetScoreboardPlayer( file.selectedPlayer )
}

var function GetScoreBoardFooterRui()
{
	return Hud_GetRui( file.footer )
}

void function SetScoreboardUpdateCallback( void functionref( entity, var ) func )
{
	file.scoreboardUpdateCallback = func
}
