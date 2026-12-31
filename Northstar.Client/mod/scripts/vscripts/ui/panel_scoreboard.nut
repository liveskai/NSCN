global function InitScoreboardPanel
global function AddNorthstarMatchScoreboardMenu
global function OpenHistoricalMatchScoreboard

const int MAX_TEAM_ELEMS = 8
const int TOTAL_SCOREBOARD_ROWS = 16

enum eTeamRelationship
{
	MIXED,
	FRIENDLY,
	ENEMY
}

struct ScoreboardEloCell
{
	bool hasElo = false
	int pr = 0
	int eloAfter = 0
	int eloDelta = 0
}

struct ScoreboardViewPlayer
{
	string name = ""
	string xuid = ""
	int callsignIconIndex = 0
	array<int> scores
	ScoreboardEloCell elo
	int sortKey = 0
}

struct ScoreboardViewTeam
{
	string faction = ""
	int score = 0
	int maxTeamSize = MAX_TEAM_ELEMS
	array<ScoreboardViewPlayer> players
}

struct ScoreboardViewModel
{
	string gameModeString = ""
	string mapString = ""
	string infoBanner = ""
	int myTeam = TEAM_MILITIA
	string myXuid = ""
	bool hasTeams = true
	int winningTeamOverride = 0
	bool showEloColumns = false
	string eloStatusText = ""
	table<int, ScoreboardViewTeam> teamsData
}

struct ScoreboardWidgets
{
	var menu = null
	var panel = null
	var modeAndMap = null
	var columnTitles = null
	var eloColumnTitles = null
	var eloStatusLabel = null
	var matchInfoBanner = null
	var loadingLabel = null
	var teamOffset = null
	var eloOffset = null
	var teamSpacer = null
	var scrollHintTop = null
	var scrollHintBottom = null
	var scrollHintFFA = null
	array<var> rows
	array<var> eloRows
	array<var> teamDisplays
	array<string> rowXuids
	array<string> rowNames
	int scrollTop = 0
	int scrollBottom = 0
	ScoreboardViewModel ornull lastVm = null
	bool lastIsPending = false
}

struct
{
	ScoreboardWidgets postGameWidgets
	bool postGameVisible = false
	int lastPostGameEloRev = -1

	ScoreboardWidgets histWidgets
	bool histOpen = false
	bool histNeedsInitialFocus = false
	int lastHistRev = -1
	int lastDemoRev = -1
	string histMatchId = ""
	string histFallbackMode = ""
	string histFallbackMap = ""
	string histFallbackTime = ""
	string histFocusUserId = ""
	bool scrollCallbacksRegistered = false
} file

// ============================================================================
// Helpers
// ============================================================================

int function SbRoundFloatToInt( float v )
{
	if ( v >= 0.0 )
		return int( v + 0.5 )
	return int( v - 0.5 )
}

string function SbFormatSignedDelta( int d )
{
	if ( d > 0 )
		return "+" + d
	return string( d )
}

string function SbFormatDuration( int totalSeconds )
{
	if ( totalSeconds <= 0 )
		return ""
	int mins = totalSeconds / 60
	int secs = totalSeconds % 60
	return format( "%d:%02d", mins, secs )
}

string function SbNormalizeGameModeToken( string mode )
{
	if ( mode == "aittdm" )
		return "aitdm"
	return mode
}

void function BindScoreboardWidgets( ScoreboardWidgets w, var menu, var panel )
{
	w.menu = menu
	w.panel = panel
	w.modeAndMap = Hud_GetChild( panel, "ModeAndMap" )
	w.columnTitles = Hud_GetChild( panel, "ColumnTitles" )
	w.eloColumnTitles = Hud_GetChild( panel, "EloColumnTitles" )
	w.eloStatusLabel = Hud_GetChild( panel, "EloStatusLabel" )
	w.matchInfoBanner = Hud_GetChild( panel, "MatchInfoBanner" )
	w.loadingLabel = Hud_GetChild( panel, "LoadingOverlayLabel" )
	w.teamOffset = Hud_GetChild( panel, "TeamOffset" )
	w.eloOffset = Hud_GetChild( panel, "EloOffset" )
	w.teamSpacer = Hud_GetChild( panel, "TeamSpacer" )
	w.scrollHintTop = Hud_HasChild( panel, "ScrollHintTop" ) ? Hud_GetChild( panel, "ScrollHintTop" ) : null
	w.scrollHintBottom = Hud_HasChild( panel, "ScrollHintBottom" ) ? Hud_GetChild( panel, "ScrollHintBottom" ) : null
	w.scrollHintFFA = Hud_HasChild( panel, "ScrollHintFFA" ) ? Hud_GetChild( panel, "ScrollHintFFA" ) : null

	w.teamDisplays.clear()
	w.teamDisplays.append( Hud_GetChild( panel, "TeamDisplay0" ) )
	w.teamDisplays.append( Hud_GetChild( panel, "TeamDisplay1" ) )

	w.rows.clear()
	w.eloRows.clear()
	w.rowXuids.clear()
	w.rowNames.clear()
	for ( int i = 0; i < TOTAL_SCOREBOARD_ROWS; i++ )
	{
		var row = Hud_GetChild( panel, "Row" + i )
		Hud_AddEventHandler( row, UIE_CLICK, OnPostGameScoreboardRow_Activate )
		Hud_AddEventHandler( row, UIE_GET_FOCUS, OnPostGameScoreboardRow_GetFocus )
		Hud_AddEventHandler( row, UIE_LOSE_FOCUS, OnPostGameScoreboardRow_LoseFocus )
		w.rows.append( row )
		w.eloRows.append( Hud_GetChild( panel, "EloRow" + i ) )
		w.rowXuids.append( "" )
		w.rowNames.append( "" )
	}
}

void function SetEloRowHeight( var eloPanel, int h, int textOffsetY = 0, int textHOverride = 0 )
{
	int panelW = Hud_GetWidth( eloPanel )
	int textH = ( textHOverride > 0 ) ? textHOverride : maxint( 1, h - textOffsetY )
	Hud_SetHeight( eloPanel, h )

	var bg = Hud_GetChild( eloPanel, "Bg" )
	Hud_SetWidth( bg, panelW )
	Hud_SetHeight( bg, h )

	var prLbl = Hud_GetChild( eloPanel, "CellPR" )
	var eloLbl = Hud_GetChild( eloPanel, "CellElo" )
	var deltaLbl = Hud_GetChild( eloPanel, "CellDelta" )
	Hud_SetY( prLbl, textOffsetY )
	Hud_SetY( eloLbl, textOffsetY )
	Hud_SetY( deltaLbl, textOffsetY )
	Hud_SetHeight( prLbl, textH )
	Hud_SetHeight( eloLbl, textH )
	Hud_SetHeight( deltaLbl, textH )
}

void function SetEloRuiCell( var cellPanel, string text, float fontSize, vector color )
{
	var rui = Hud_GetRui( cellPanel )
	RuiSetFloat( rui, "fontSize", fontSize )
	RuiSetFloat( rui, "style1FontScale", 1.0 )
	RuiSetFloat3( rui, "style1Color", color )
	if ( text != "" )
		RuiSetString( rui, "messageText", "`1" + text )
	else
		RuiSetString( rui, "messageText", "" )
}

void function SetEloRowBackground( var eloPanel, int relationship, bool isLocal, bool isEmpty, bool isFocused = false )
{
	var bgRui = Hud_GetRui( Hud_GetChild( eloPanel, "Bg" ) )
	RuiSetBool( bgRui, "isVisible", true )
	RuiSetBool( bgRui, "isEmpty", isEmpty )
	RuiSetBool( bgRui, "isFocused", isFocused )
	RuiSetInt( bgRui, "relationship", isLocal ? 0 : relationship )
	RuiSetString( bgRui, "playerName", "" )
	RuiSetImage( bgRui, "playerIcon", $"" )
	RuiSetInt( bgRui, "numColumns", 0 )
}

void function ClearEloRowCells( var eloPanel )
{
	SetEloRuiCell( Hud_GetChild( eloPanel, "CellPR" ), "", 20.5, <0.96, 0.96, 0.96> )
	SetEloRuiCell( Hud_GetChild( eloPanel, "CellElo" ), "", 20.5, <0.96, 0.96, 0.96> )
	SetEloRuiCell( Hud_GetChild( eloPanel, "CellDelta" ), "", 20.5, <0.96, 0.96, 0.96> )
}

void function SetEloRowCells( var eloPanel, ScoreboardEloCell cell, bool isLocal, bool isPending )
{
	var prCell = Hud_GetChild( eloPanel, "CellPR" )
	var eloCell = Hud_GetChild( eloPanel, "CellElo" )
	var deltaCell = Hud_GetChild( eloPanel, "CellDelta" )

	vector colLocal = <254.0 / 255.0, 184.0 / 255.0, 0.0>
	vector colNormal = <245.0 / 255.0, 245.0 / 255.0, 245.0 / 255.0>
	vector colMuted = <180.0 / 255.0, 180.0 / 255.0, 180.0 / 255.0>
	vector colGain = <160.0 / 255.0, 255.0 / 255.0, 160.0 / 255.0>
	vector colLoss = <255.0 / 255.0, 130.0 / 255.0, 120.0 / 255.0>
	vector colFlat = <210.0 / 255.0, 210.0 / 255.0, 210.0 / 255.0>

	if ( cell.hasElo )
	{
		SetEloRuiCell( prCell, string( cell.pr ), 20.5, isLocal ? colLocal : colNormal )
		SetEloRuiCell( eloCell, string( cell.eloAfter ), 20.5, isLocal ? colLocal : colNormal )

		vector deltaCol = colFlat
		if ( cell.eloDelta > 0 )
			deltaCol = colGain
		else if ( cell.eloDelta < 0 )
			deltaCol = colLoss
		SetEloRuiCell( deltaCell, SbFormatSignedDelta( cell.eloDelta ), 20.5, deltaCol )
	}
	else
	{
		string placeholder = isPending ? "..." : "—"
		SetEloRuiCell( prCell, placeholder, 20.5, colMuted )
		SetEloRuiCell( eloCell, placeholder, 20.5, colMuted )
		SetEloRuiCell( deltaCell, placeholder, 20.5, colMuted )
	}
}

void function HideScoreboardContent( ScoreboardWidgets w )
{
	Hud_SetVisible( w.columnTitles, false )
	Hud_SetVisible( w.eloColumnTitles, false )
	Hud_SetVisible( w.eloStatusLabel, false )
	if ( w.scrollHintTop != null )
		Hud_SetVisible( w.scrollHintTop, false )
	if ( w.scrollHintBottom != null )
		Hud_SetVisible( w.scrollHintBottom, false )
	if ( w.scrollHintFFA != null )
		Hud_SetVisible( w.scrollHintFFA, false )
	w.lastVm = null
	foreach ( elem in w.teamDisplays )
		RuiSetBool( Hud_GetRui( elem ), "isVisible", false )
	for ( int i = 0; i < w.rows.len(); i++ )
	{
		Hud_SetEnabled( w.rows[i], false )
		RuiSetBool( Hud_GetRui( w.rows[i] ), "isVisible", false )
		Hud_SetVisible( w.eloRows[i], false )
	}
}

asset function ResolveTeamLogoImage( int team, string faction )
{
	if ( faction != "" )
	{
		try
		{
			ItemDisplayData factionDisplayData = GetItemDisplayData( faction )
			return factionDisplayData.image
		}
		catch ( ex ) {}
	}
	if ( team == TEAM_IMC )
		return $"rui/hud/scoreboard/logo_imc"
	return $"rui/hud/scoreboard/logo_mcorp"
}

array<string> function SafeGetScoreboardColumnTitles( string gameModeString )
{
	array<string> titles
	try
	{
		titles = GameMode_GetScoreboardColumnTitles( gameModeString )
	}
	catch ( ex ) {}

	if ( titles.len() == 0 )
		titles = [ "#SCOREBOARD_SCORE", "#SCOREBOARD_KILLS", "#SCOREBOARD_DEATHS" ]
	return titles
}

void function UpdateScoreboardColumnTitles( ScoreboardWidgets w, ScoreboardViewModel vm )
{
	array<string> columnTitles = SafeGetScoreboardColumnTitles( vm.gameModeString )
	int count = minint( columnTitles.len(), 4 )

	Hud_SetVisible( w.columnTitles, true )
	var rui = Hud_GetRui( w.columnTitles )
	RuiSetInt( rui, "numColumns", count )

	array<string> titleArgs = [ "title1", "title2", "title3", "title4" ]
	for ( int i = 0; i < count; i++ )
		RuiSetString( rui, titleArgs[i], columnTitles[i] )

	if ( vm.showEloColumns )
	{
		// dialog_grid_pager_title (1x1 RUI) scales glyph height directly with panel height:
		// 24px cell height matches vanilla ColumnTitles (18px CJK), aligned to baseline 7px above Row0.
		int titleH = Hud_GetHeight( w.columnTitles )
		int titleCellH = maxint( 1, int( ContentScaledY( 24 ) ) )
		int titleOffsetY = maxint( 0, titleH - titleCellH - int( ContentScaledY( 7 ) ) )
		SetEloRowHeight( w.eloColumnTitles, titleH, titleOffsetY, titleCellH )
		RuiSetBool( Hud_GetRui( Hud_GetChild( w.eloColumnTitles, "Bg" ) ), "isVisible", false )
		vector titleCol = <0.96, 0.96, 0.96>
		SetEloRuiCell( Hud_GetChild( w.eloColumnTitles, "CellPR" ), Localize( "#ELO_SB_PR" ), 13.0, titleCol )
		SetEloRuiCell( Hud_GetChild( w.eloColumnTitles, "CellElo" ), Localize( "#ELO_SB_ELO" ), 13.0, titleCol )
		SetEloRuiCell( Hud_GetChild( w.eloColumnTitles, "CellDelta" ), Localize( "#ELO_SB_DELTA" ), 13.0, titleCol )
		Hud_SetVisible( w.eloColumnTitles, true )
	}
	else
	{
		Hud_SetVisible( w.eloColumnTitles, false )
	}

	if ( vm.eloStatusText != "" )
	{
		Hud_SetText( w.eloStatusLabel, vm.eloStatusText )
		Hud_SetVisible( w.eloStatusLabel, true )
	}
	else
	{
		Hud_SetVisible( w.eloStatusLabel, false )
	}
}

int function ClampScrollOffset( int offset, int totalCount, int windowSize )
{
	int maxOffset = maxint( 0, totalCount - windowSize )
	if ( offset < 0 )
		return 0
	if ( offset > maxOffset )
		return maxOffset
	return offset
}

void function UpdateScrollHintLabel( var hintLabel, int offset, int windowSize, int totalCount )
{
	if ( hintLabel == null )
		return

	if ( totalCount <= windowSize )
	{
		Hud_SetVisible( hintLabel, false )
		return
	}

	int startNum = offset + 1
	int endNum = minint( totalCount, offset + windowSize )
	string upMark = offset > 0 ? "^ " : ""
	string downMark = endNum < totalCount ? " v" : ""
	Hud_SetText( hintLabel, format( "%s%d-%d / %d%s", upMark, startNum, endNum, totalCount, downMark ) )
	Hud_SetVisible( hintLabel, true )
}

int function UpdateScoreboardRowsForTeam( ScoreboardWidgets w, ScoreboardViewModel vm, ScoreboardViewTeam teamData, int relationship, bool won = false, bool isPending = false, int scrollOffset = 0 )
{
	int first
	int last

	if ( relationship == eTeamRelationship.MIXED )
	{
		relationship = eTeamRelationship.ENEMY
		first = 0
		last = MAX_TEAM_ELEMS * 2
	}
	else if ( won )
	{
		first = 0
		last = first + MAX_TEAM_ELEMS
	}
	else
	{
		first = MAX_TEAM_ELEMS
		last = first + MAX_TEAM_ELEMS
	}

	int windowSize = last - first
	int totalPlayers = teamData.players.len()
	int clampedOffset = ClampScrollOffset( scrollOffset, totalPlayers, windowSize )
	int visibleMaxSlots = minint( windowSize, maxint( totalPlayers, teamData.maxTeamSize ) )

	array<string> scoreArgs = [ "playerScore1", "playerScore2", "playerScore3", "playerScore4" ]
	var focusedElem = GetFocus()

	for ( int i = 0; i < windowSize; i++ )
	{
		int slotIdx = first + i
		int dataIdx = clampedOffset + i
		var row = w.rows[slotIdx]
		var eloRow = w.eloRows[slotIdx]
		var rui = Hud_GetRui( row )

		if ( dataIdx < totalPlayers )
		{
			ScoreboardViewPlayer p = teamData.players[dataIdx]
			Hud_SetEnabled( row, true )
			RuiSetBool( rui, "isVisible", true )
			RuiSetBool( rui, "isEmpty", false )
			RuiSetString( rui, "playerName", p.name )

			bool isLocal = ( vm.myXuid != "" && p.xuid == vm.myXuid )
			if ( isLocal )
				RuiSetInt( rui, "relationship", 0 )
			else
				RuiSetInt( rui, "relationship", relationship )

			CallsignIcon callsignIcon
			try
			{
				callsignIcon = CallsignIcon_GetByIndex( maxint( 0, p.callsignIconIndex ) )
			}
			catch ( iconEx )
			{
				callsignIcon = CallsignIcon_GetByIndex( 0 )
			}
			RuiSetImage( rui, "playerIcon", callsignIcon.image )

			int numCols = minint( p.scores.len(), 4 )
			RuiSetInt( rui, "numColumns", numCols )
			for ( int scoreIndex = 0; scoreIndex < numCols; scoreIndex++ )
				RuiSetInt( rui, scoreArgs[scoreIndex], p.scores[scoreIndex] )

			w.rowXuids[slotIdx] = p.xuid
			w.rowNames[slotIdx] = p.name

			if ( vm.showEloColumns )
			{
				// Match vanilla PostGameScoreboardRow digit height (16px inside 35px row -> 0.727x cell height, vertically centered).
				int rowH = Hud_GetHeight( row )
				int cellH = maxint( 1, int( rowH * 0.727 + 0.5 ) )
				int cellOffsetY = ( rowH - cellH ) / 2
				SetEloRowHeight( eloRow, rowH, cellOffsetY, cellH )
				SetEloRowBackground( eloRow, relationship, isLocal, false, focusedElem == row )
				SetEloRowCells( eloRow, p.elo, isLocal, isPending )
				Hud_SetVisible( eloRow, true )
			}
			else
			{
				Hud_SetVisible( eloRow, false )
			}
		}
		else if ( i < visibleMaxSlots )
		{
			w.rowXuids[slotIdx] = ""
			w.rowNames[slotIdx] = ""
			Hud_SetEnabled( row, false )
			RuiSetBool( rui, "isVisible", true )
			RuiSetBool( rui, "isEmpty", true )
			RuiSetInt( rui, "relationship", relationship )
			if ( vm.showEloColumns )
			{
				int rowH = Hud_GetHeight( row )
				int cellH = maxint( 1, int( rowH * 0.727 + 0.5 ) )
				int cellOffsetY = ( rowH - cellH ) / 2
				SetEloRowHeight( eloRow, rowH, cellOffsetY, cellH )
				SetEloRowBackground( eloRow, relationship, false, true )
				ClearEloRowCells( eloRow )
				Hud_SetVisible( eloRow, true )
			}
			else
			{
				Hud_SetVisible( eloRow, false )
			}
		}
		else
		{
			w.rowXuids[slotIdx] = ""
			w.rowNames[slotIdx] = ""
			Hud_SetEnabled( row, false )
			RuiSetBool( rui, "isVisible", false )
			Hud_SetVisible( eloRow, false )
		}
	}

	return clampedOffset
}

void function RenderScoreboardWidgets( ScoreboardWidgets w, ScoreboardViewModel vm, bool isPending = false )
{
	w.lastVm = vm
	w.lastIsPending = isPending

	Hud_SetVisible( w.loadingLabel, false )

	var modeAndMapRui = Hud_GetRui( w.modeAndMap )
	string modeDisplay = vm.gameModeString
	try
	{
		modeDisplay = GetGameModeDisplayName( vm.gameModeString )
	}
	catch ( modeEx ) {}

	string mapDisplay = vm.mapString
	try
	{
		mapDisplay = GetMapDisplayNameAllCaps( vm.mapString )
	}
	catch ( mapEx ) {}

	RuiSetString( modeAndMapRui, "mode", modeDisplay )
	RuiSetString( modeAndMapRui, "map", mapDisplay )

	if ( vm.infoBanner != "" )
	{
		Hud_SetText( w.matchInfoBanner, vm.infoBanner )
		Hud_SetVisible( w.matchInfoBanner, true )
	}
	else
	{
		Hud_SetVisible( w.matchInfoBanner, false )
	}

	UpdateScoreboardColumnTitles( w, vm )

	int teamDisplayWidth = 0
	int spacerHeight = int( ContentScaledY( 2 ) )

	if ( vm.hasTeams && vm.teamsData.len() > 1 )
	{
		teamDisplayWidth = int( ContentScaledX( 192 ) )
		spacerHeight = int( ContentScaledY( 12 ) )
		if ( w.scrollHintFFA != null )
			Hud_SetVisible( w.scrollHintFFA, false )

		int winningTeam = vm.winningTeamOverride
		if ( winningTeam == 0 || !( winningTeam in vm.teamsData ) )
		{
			int defaultTeam = ( vm.myTeam in vm.teamsData ) ? vm.myTeam : TEAM_MILITIA
			if ( !( defaultTeam in vm.teamsData ) )
			{
				foreach ( t, _ in vm.teamsData )
				{
					defaultTeam = t
					break
				}
			}
			int bestScore = vm.teamsData[defaultTeam].score
			winningTeam = defaultTeam
			foreach ( team, teamData in vm.teamsData )
			{
				if ( teamData.score > bestScore )
				{
					bestScore = teamData.score
					winningTeam = team
				}
			}
		}

		foreach ( team, teamData in vm.teamsData )
		{
			int relationship = ( team == vm.myTeam ) ? eTeamRelationship.FRIENDLY : eTeamRelationship.ENEMY
			bool won = ( team == winningTeam )

			if ( won )
			{
				w.scrollTop = UpdateScoreboardRowsForTeam( w, vm, teamData, relationship, true, isPending, w.scrollTop )
				UpdateScrollHintLabel( w.scrollHintTop, w.scrollTop, MAX_TEAM_ELEMS, teamData.players.len() )
			}
			else
			{
				w.scrollBottom = UpdateScoreboardRowsForTeam( w, vm, teamData, relationship, false, isPending, w.scrollBottom )
				UpdateScrollHintLabel( w.scrollHintBottom, w.scrollBottom, MAX_TEAM_ELEMS, teamData.players.len() )
			}

			var teamDisplay = won ? w.teamDisplays[0] : w.teamDisplays[1]
			var rui = Hud_GetRui( teamDisplay )
			RuiSetImage( rui, "logo", ResolveTeamLogoImage( team, teamData.faction ) )
			RuiSetInt( rui, "score", teamData.score )
			RuiSetBool( rui, "isVisible", true )
		}
	}
	else
	{
		ScoreboardViewTeam singleTeam
		if ( 0 in vm.teamsData )
			singleTeam = vm.teamsData[0]
		else
		{
			foreach ( _, tData in vm.teamsData )
			{
				singleTeam = tData
				break
			}
		}

		w.scrollTop = UpdateScoreboardRowsForTeam( w, vm, singleTeam, eTeamRelationship.MIXED, false, isPending, w.scrollTop )
		w.scrollBottom = 0
		if ( w.scrollHintTop != null )
			Hud_SetVisible( w.scrollHintTop, false )
		if ( w.scrollHintBottom != null )
			Hud_SetVisible( w.scrollHintBottom, false )
		UpdateScrollHintLabel( w.scrollHintFFA, w.scrollTop, TOTAL_SCOREBOARD_ROWS, singleTeam.players.len() )

		foreach ( elem in w.teamDisplays )
			RuiSetBool( Hud_GetRui( elem ), "isVisible", false )
	}

	foreach ( teamDisplay in w.teamDisplays )
		Hud_SetWidth( teamDisplay, teamDisplayWidth )

	// Center the visible [TeamDisplay logo (left) + Row (852) + EloCols (right)] block using
	// spacer widths only (never Hud_SetX on a sibling-pinned element). TeamDisplay0/1 sit 12px
	// closer to Row0/8 and have ~27px transparent left margin, so subtracting 39px centers the
	// actual team logo ink symmetrically against the right edge of the table bars.
	int eloWidth = vm.showEloColumns ? int( ContentScaledX( 348 ) ) : 0
	int visualTeamWidth = ( teamDisplayWidth > 0 ) ? maxint( 0, teamDisplayWidth - int( ContentScaledX( 42 ) ) ) : 0
	int centerShift = ( visualTeamWidth - eloWidth ) / 2
	if ( centerShift >= 0 )
	{
		Hud_SetWidth( w.teamOffset, centerShift )
		Hud_SetWidth( w.eloOffset, 0 )
	}
	else
	{
		Hud_SetWidth( w.teamOffset, 0 )
		Hud_SetWidth( w.eloOffset, -centerShift )
	}
	Hud_SetHeight( w.teamSpacer, spacerHeight )
}

// ============================================================================
// Post-Game Scoreboard Tab (PostGameMenu -> ScoreboardPanel)
// ============================================================================

void function InitScoreboardPanel()
{
	RegisterSignal( "PostGameScoreboardHidden" )

	var panel = GetPanel( "ScoreboardPanel" )
	var menu = GetParentMenu( panel )

	SetPanelTabTitle( panel, "#POSTGAME_SCOREBOARD" )

	AddPanelEventHandler( panel, eUIEvent.PANEL_SHOW, OnShowScoreboardPanel )
	AddPanelEventHandler( panel, eUIEvent.PANEL_HIDE, OnHideScoreboardPanel )

	BindScoreboardWidgets( file.postGameWidgets, menu, panel )

	AddPanelFooterOption( panel, BUTTON_A, "#A_BUTTON_VIEW_PROFILE", "", null, IsPostGameViewProfileValid )
	AddPanelFooterOption( panel, BUTTON_B, "#B_BUTTON_CLOSE", "#CLOSE" )
	AddPanelFooterOption( panel, BUTTON_BACK, "", "", ClosePostGameMenu )
}

bool function IsPostGameRankedMatch()
{
	if ( !IsPersistenceAvailable() )
		return true
	bool isPrivate = false
	bool isRanked = true
	try
	{
		isPrivate = expect bool( GetPersistentVar( "postGameData.privateMatch" ) )
		isRanked = expect bool( GetPersistentVar( "postGameData.ranked" ) )
	}
	catch ( pdataEx ) {}
	return !isPrivate && isRanked
}

ScoreboardViewModel function BuildPostGameViewModel()
{
	postGameDataDef matchData = GetPostGameData()

	ScoreboardViewModel vm
	vm.gameModeString = PersistenceGetEnumItemNameForIndex( "gameModes", matchData.gameMode )
	vm.mapString = PersistenceGetEnumItemNameForIndex( "maps", matchData.map )
	vm.myTeam = matchData.myTeam
	vm.myXuid = matchData.myXuid
	vm.hasTeams = matchData.teamsData.len() > 1

	string activeMatchId = NSGetActiveMatchId()
	int eloState = NSMatchEloGetState()
	vm.showEloColumns = ( IsPostGameRankedMatch() && activeMatchId != "" && eloState != 0 )

	if ( vm.showEloColumns )
	{
		if ( eloState == 1 )
			vm.eloStatusText = Localize( "#ELO_SB_PENDING" )
		else if ( eloState == 3 )
			vm.eloStatusText = Localize( "#ELO_SB_UNRATED" )
		else if ( eloState == 4 )
			vm.eloStatusText = Localize( "#ELO_SB_UNAVAILABLE" )
	}

	foreach ( team, srcTeam in matchData.teamsData )
	{
		ScoreboardViewTeam dstTeam
		dstTeam.faction = srcTeam.faction
		dstTeam.score = srcTeam.score
		dstTeam.maxTeamSize = srcTeam.maxTeamSize

		foreach ( srcPlayer in srcTeam.playersData )
		{
			ScoreboardViewPlayer dstPlayer
			dstPlayer.name = srcPlayer.name
			dstPlayer.xuid = srcPlayer.xuid
			dstPlayer.callsignIconIndex = srcPlayer.callsignIconIndex
			dstPlayer.scores = clone srcPlayer.scores

			if ( vm.showEloColumns && eloState == 2 && srcPlayer.xuid != "" && NSMatchEloHasPlayer( srcPlayer.xuid ) )
			{
				dstPlayer.elo.hasElo = true
				dstPlayer.elo.pr = SbRoundFloatToInt( NSMatchEloGetPR( srcPlayer.xuid ) )
				dstPlayer.elo.eloAfter = SbRoundFloatToInt( NSMatchEloGetAfter( srcPlayer.xuid ) )
				dstPlayer.elo.eloDelta = SbRoundFloatToInt( NSMatchEloGetDelta( srcPlayer.xuid ) )
			}

			dstTeam.players.append( dstPlayer )
		}

		vm.teamsData[team] <- dstTeam
	}

	return vm
}

void function RefreshPostGameScoreboard()
{
	ScoreboardViewModel vm = BuildPostGameViewModel()
	bool isPending = ( vm.showEloColumns && NSMatchEloGetState() == 1 )
	RenderScoreboardWidgets( file.postGameWidgets, vm, isPending )
}

void function RegisterScoreboardScrollCallbacks()
{
	if ( file.scrollCallbacksRegistered )
		return

	RegisterButtonPressedCallback( MOUSE_WHEEL_UP, OnScoreboardScrollUp )
	RegisterButtonPressedCallback( MOUSE_WHEEL_DOWN, OnScoreboardScrollDown )
	RegisterButtonPressedCallback( KEY_PAGEUP, OnScoreboardPageUp )
	RegisterButtonPressedCallback( KEY_PAGEDOWN, OnScoreboardPageDown )
	file.scrollCallbacksRegistered = true
}

void function DeregisterScoreboardScrollCallbacks()
{
	if ( !file.scrollCallbacksRegistered || file.histOpen || file.postGameVisible )
		return

	try { DeregisterButtonPressedCallback( MOUSE_WHEEL_UP, OnScoreboardScrollUp ) } catch ( exWheelUp ) {}
	try { DeregisterButtonPressedCallback( MOUSE_WHEEL_DOWN, OnScoreboardScrollDown ) } catch ( exWheelDown ) {}
	try { DeregisterButtonPressedCallback( KEY_PAGEUP, OnScoreboardPageUp ) } catch ( exPageUp ) {}
	try { DeregisterButtonPressedCallback( KEY_PAGEDOWN, OnScoreboardPageDown ) } catch ( exPageDown ) {}
	file.scrollCallbacksRegistered = false
}

vector ornull function SafeGetCursorPosition()
{
	try
	{
		return NSGetCursorPosition()
	}
	catch ( ex ) {}
	return null
}

float function GetScoreboardTeamSplitY( ScoreboardWidgets w )
{
	if ( w.teamSpacer != null )
	{
		int spacerY = Hud_GetAbsY( w.teamSpacer )
		int spacerH = Hud_GetHeight( w.teamSpacer )
		if ( spacerY > 0 )
			return float( spacerY ) + float( spacerH ) * 0.5
	}
	return float( GetScreenSize()[1] ) * 0.53
}

void function ApplyActiveScoreboardScroll( int delta, bool preferCursor )
{
	if ( file.histOpen )
		ApplyScoreboardScrollToWidgets( file.histWidgets, delta, preferCursor )
	else if ( file.postGameVisible )
		ApplyScoreboardScrollToWidgets( file.postGameWidgets, delta, preferCursor )
}

void function ApplyScoreboardScrollToWidgets( ScoreboardWidgets w, int delta, bool preferCursor )
{
	if ( w.lastVm == null || uiGlobal.activeMenu != w.menu )
		return

	ScoreboardViewModel vm = expect ScoreboardViewModel( w.lastVm )
	if ( !vm.hasTeams || vm.teamsData.len() <= 1 )
	{
		int totalCount = 0
		if ( 0 in vm.teamsData )
			totalCount = vm.teamsData[0].players.len()
		else
		{
			foreach ( _, tData in vm.teamsData )
			{
				totalCount = tData.players.len()
				break
			}
		}

		int nextOffset = ClampScrollOffset( w.scrollTop + delta, totalCount, TOTAL_SCOREBOARD_ROWS )
		if ( nextOffset == w.scrollTop )
			return
		w.scrollTop = nextOffset
		RenderScoreboardWidgets( w, vm, w.lastIsPending )
		return
	}

	int winningTeam = vm.winningTeamOverride
	if ( winningTeam == 0 || !( winningTeam in vm.teamsData ) )
	{
		int defaultTeam = ( vm.myTeam in vm.teamsData ) ? vm.myTeam : TEAM_MILITIA
		if ( !( defaultTeam in vm.teamsData ) )
		{
			foreach ( t, _ in vm.teamsData )
			{
				defaultTeam = t
				break
			}
		}
		int bestScore = vm.teamsData[defaultTeam].score
		winningTeam = defaultTeam
		foreach ( team, teamData in vm.teamsData )
		{
			if ( teamData.score > bestScore )
			{
				bestScore = teamData.score
				winningTeam = team
			}
		}
	}

	int topCount = 0
	int bottomCount = 0
	foreach ( team, teamData in vm.teamsData )
	{
		if ( team == winningTeam )
			topCount = teamData.players.len()
		else
			bottomCount = teamData.players.len()
	}

	bool topCanScroll = topCount > MAX_TEAM_ELEMS
	bool bottomCanScroll = bottomCount > MAX_TEAM_ELEMS
	if ( !topCanScroll && !bottomCanScroll )
		return

	bool scrollBottom = false
	if ( topCanScroll && bottomCanScroll )
	{
		int focusIdx = w.rows.find( GetFocus() )
		if ( !preferCursor && focusIdx >= 0 )
		{
			scrollBottom = ( focusIdx >= MAX_TEAM_ELEMS )
		}
		else
		{
			vector ornull cursorPos = SafeGetCursorPosition()
			if ( cursorPos != null )
			{
				expect vector( cursorPos )
				float midY = GetScoreboardTeamSplitY( w )
				scrollBottom = ( cursorPos.y >= midY )
			}
			else
			{
				scrollBottom = ( focusIdx >= MAX_TEAM_ELEMS )
			}
		}
	}
	else
	{
		scrollBottom = bottomCanScroll
	}

	if ( scrollBottom )
	{
		int nextBottom = ClampScrollOffset( w.scrollBottom + delta, bottomCount, MAX_TEAM_ELEMS )
		if ( nextBottom == w.scrollBottom )
			return
		w.scrollBottom = nextBottom
	}
	else
	{
		int nextTop = ClampScrollOffset( w.scrollTop + delta, topCount, MAX_TEAM_ELEMS )
		if ( nextTop == w.scrollTop )
			return
		w.scrollTop = nextTop
	}

	RenderScoreboardWidgets( w, vm, w.lastIsPending )
}

void function OnScoreboardScrollUp( var button )
{
	ApplyActiveScoreboardScroll( -2, true )
}

void function OnScoreboardScrollDown( var button )
{
	ApplyActiveScoreboardScroll( 2, true )
}

void function OnScoreboardPageUp( var button )
{
	ApplyActiveScoreboardScroll( -MAX_TEAM_ELEMS, false )
}

void function OnScoreboardPageDown( var button )
{
	ApplyActiveScoreboardScroll( MAX_TEAM_ELEMS, false )
}

void function OnShowScoreboardPanel()
{
	file.postGameVisible = true
	file.postGameWidgets.scrollTop = 0
	file.postGameWidgets.scrollBottom = 0
	file.lastPostGameEloRev = NSMatchEloGetRevision()
	RegisterScoreboardScrollCallbacks()

	RefreshPostGameScoreboard()
	Hud_SetFocused( file.postGameWidgets.rows[0] )

	if ( IsPostGameRankedMatch() && NSGetActiveMatchId() != "" && NSMatchEloGetState() == 1 )
		thread PostGameScoreboardEloPollThread()
}

void function OnHideScoreboardPanel()
{
	file.postGameVisible = false
	file.postGameWidgets.lastVm = null
	DeregisterScoreboardScrollCallbacks()
	Signal( uiGlobal.signalDummy, "PostGameScoreboardHidden" )
}

void function PostGameScoreboardEloPollThread()
{
	Signal( uiGlobal.signalDummy, "PostGameScoreboardHidden" )
	EndSignal( uiGlobal.signalDummy, "PostGameScoreboardHidden" )

	while ( file.postGameVisible && NSGetActiveMatchId() != "" )
	{
		int st = NSMatchEloGetState()
		if ( st == 1 )
			NSMatchEloPollIfNeeded()

		int rev = NSMatchEloGetRevision()
		if ( rev != file.lastPostGameEloRev )
		{
			file.lastPostGameEloRev = rev
			RefreshPostGameScoreboard()
		}

		if ( st != 1 )
			break

		wait 0.2
	}
}

// ============================================================================
// Reusable Historical Match Scoreboard Menu (MatchScoreboardMenu)
// ============================================================================

void function AddNorthstarMatchScoreboardMenu()
{
	AddMenu( "MatchScoreboardMenu", $"resource/ui/menus/ns_match_scoreboard.menu", InitMatchScoreboardMenu, "#ELO_HISTORICAL_SCOREBOARD_TITLE" )
}

void function InitMatchScoreboardMenu()
{
	RegisterSignal( "MatchScoreboardClosed" )

	var menu = GetMenu( "MatchScoreboardMenu" )
	var panel = Hud_GetChild( menu, "ScoreboardPanel" )

	BindScoreboardWidgets( file.histWidgets, menu, panel )

	AddMenuEventHandler( menu, eUIEvent.MENU_OPEN, OnOpenMatchScoreboardMenu )
	AddMenuEventHandler( menu, eUIEvent.MENU_CLOSE, OnCloseMatchScoreboardMenu )

	AddMenuFooterOption( menu, BUTTON_B, "#B_BUTTON_BACK", "#BACK" )
	AddMenuFooterOption( menu, BUTTON_Y, PrependControllerPrompts( BUTTON_Y, "#ELO_SB_WATCH_REPLAY" ), "#ELO_SB_WATCH_REPLAY", OnHistoricalWatchReplay, IsHistoricalWatchReplayVisible )
}

bool function IsHistoricalWatchReplayVisible()
{
	if ( !file.histOpen || !NSMatchScoreboardHasData() )
		return false
	return NSMatchScoreboardHasDemo() || NSMatchScoreboardHasLocalDemo()
}

void function OnHistoricalWatchReplay( var button )
{
	if ( !IsHistoricalWatchReplayVisible() )
		return

	int dlState = NSDemoDownloadGetState()
	if ( ( dlState == 1 || dlState == 2 || dlState == 3 ) && NSDemoDownloadGetMatchId() == file.histMatchId )
		return

	NSMatchScoreboardPlayDemo()
	RefreshHistoricalScoreboardMenu( false )
}

void function OpenHistoricalMatchScoreboard( string matchId, string fallbackMode, string fallbackMap, string fallbackTime, string focusUserId )
{
	if ( matchId == "" )
		return

	file.histMatchId = matchId
	file.histFallbackMode = fallbackMode
	file.histFallbackMap = fallbackMap
	file.histFallbackTime = fallbackTime
	file.histFocusUserId = focusUserId != "" ? focusUserId : NSGetClientUid()
	file.histNeedsInitialFocus = true

	NSRequestMatchScoreboard( matchId )
	thread OpenHistoricalMatchScoreboardNextFrame( uiGlobal.activeMenu )
}

void function OpenHistoricalMatchScoreboardNextFrame( var source )
{
	WaitFrame()
	var menu = GetMenu( "MatchScoreboardMenu" )
	if ( uiGlobal.activeMenu == source && source != menu && !file.histOpen )
		AdvanceMenu( menu )
}

void function OnOpenMatchScoreboardMenu()
{
	file.histOpen = true
	file.histNeedsInitialFocus = true
	file.histWidgets.scrollTop = 0
	file.histWidgets.scrollBottom = 0
	file.lastHistRev = NSMatchScoreboardGetRevision()
	file.lastDemoRev = NSDemoDownloadGetRevision()
	RegisterScoreboardScrollCallbacks()
	RefreshHistoricalScoreboardMenu( true )
	thread HistoricalScoreboardPollThread()
}

void function OnCloseMatchScoreboardMenu()
{
	file.histOpen = false
	file.histNeedsInitialFocus = false
	file.histWidgets.lastVm = null
	DeregisterScoreboardScrollCallbacks()
	Signal( uiGlobal.signalDummy, "MatchScoreboardClosed" )
}

void function HistoricalScoreboardPollThread()
{
	Signal( uiGlobal.signalDummy, "MatchScoreboardClosed" )
	EndSignal( uiGlobal.signalDummy, "MatchScoreboardClosed" )

	while ( file.histOpen )
	{
		int rev = NSMatchScoreboardGetRevision()
		int demoRev = NSDemoDownloadGetRevision()
		bool histChanged = ( rev != file.lastHistRev )
		if ( histChanged || demoRev != file.lastDemoRev )
		{
			file.lastHistRev = rev
			file.lastDemoRev = demoRev
			RefreshHistoricalScoreboardMenu( histChanged )
			UpdateFooterOptions()
		}
		wait 0.1
	}
}

array<int> function ExtractHistoricalPlayerColumns( string mode, int idx )
{
	string m = SbNormalizeGameModeToken( mode )
	if ( m == "aitdm" )
	{
		return [
			NSMatchScoreboardGetPlayerScore( idx ),
			NSMatchScoreboardGetPlayerPilotKills( idx ),
			NSMatchScoreboardGetPlayerTitanKills( idx ),
			NSMatchScoreboardGetPlayerNpcKills( idx )
		]
	}
	if ( m == "tdm" )
	{
		return [
			NSMatchScoreboardGetPlayerPilotKills( idx ),
			NSMatchScoreboardGetPlayerDeaths( idx ),
			NSMatchScoreboardGetPlayerAssists( idx )
		]
	}
	if ( m == "ps" )
	{
		return [
			NSMatchScoreboardGetPlayerKills( idx ),
			NSMatchScoreboardGetPlayerDeaths( idx ),
			NSMatchScoreboardGetPlayerAssists( idx )
		]
	}
	if ( m == "ctf" )
	{
		return [
			SbRoundFloatToInt( NSMatchScoreboardGetPlayerExtra( idx, "flags_captured" ) ),
			SbRoundFloatToInt( NSMatchScoreboardGetPlayerExtra( idx, "flags_returned" ) ),
			NSMatchScoreboardGetPlayerKills( idx )
		]
	}
	if ( m == "cp" )
	{
		return [
			SbRoundFloatToInt( NSMatchScoreboardGetPlayerExtra( idx, "points_captured" ) ),
			SbRoundFloatToInt( NSMatchScoreboardGetPlayerExtra( idx, "defense_seconds" ) ),
			NSMatchScoreboardGetPlayerKills( idx )
		]
	}
	if ( m == "lts" )
	{
		float dmg = NSMatchScoreboardGetPlayerExtra( idx, "titan_damage" )
		if ( dmg <= 0.0 )
			dmg = NSMatchScoreboardGetPlayerDamageDealt( idx )
		return [
			NSMatchScoreboardGetPlayerTitanKills( idx ),
			SbRoundFloatToInt( dmg )
		]
	}
	if ( m == "ttdm" )
	{
		float dmg = NSMatchScoreboardGetPlayerExtra( idx, "titan_damage" )
		if ( dmg <= 0.0 )
			dmg = NSMatchScoreboardGetPlayerDamageDealt( idx )
		int kills = NSMatchScoreboardGetPlayerTitanKills( idx )
		if ( kills == 0 )
			kills = NSMatchScoreboardGetPlayerKills( idx )
		return [
			kills,
			NSMatchScoreboardGetPlayerDeaths( idx ),
			SbRoundFloatToInt( dmg )
		]
	}
	if ( m == "ffa" )
	{
		return [
			NSMatchScoreboardGetPlayerScore( idx ),
			NSMatchScoreboardGetPlayerPilotKills( idx ),
			NSMatchScoreboardGetPlayerTitanKills( idx )
		]
	}
	if ( m == "coliseum" )
	{
		return [
			NSMatchScoreboardGetPlayerKills( idx )
		]
	}
	return [
		NSMatchScoreboardGetPlayerScore( idx ),
		NSMatchScoreboardGetPlayerKills( idx ),
		NSMatchScoreboardGetPlayerDeaths( idx )
	]
}

int function CompareViewPlayersDesc( ScoreboardViewPlayer a, ScoreboardViewPlayer b )
{
	if ( a.sortKey > b.sortKey )
		return -1
	if ( a.sortKey < b.sortKey )
		return 1
	return 0
}

ScoreboardViewModel function BuildHistoricalViewModel()
{
	ScoreboardViewModel vm
	string rawMode = NSMatchScoreboardGetGameMode()
	if ( rawMode == "" )
		rawMode = file.histFallbackMode
	vm.gameModeString = SbNormalizeGameModeToken( rawMode )

	vm.mapString = NSMatchScoreboardGetMap()
	if ( vm.mapString == "" )
		vm.mapString = file.histFallbackMap

	string reportedAt = NSMatchScoreboardGetReportedAt()
	if ( reportedAt == "" || reportedAt == "—" )
		reportedAt = file.histFallbackTime
	string dur = SbFormatDuration( NSMatchScoreboardGetDuration() )
	if ( reportedAt != "" && dur != "" )
		vm.infoBanner = reportedAt + "   •   " + dur
	else
		vm.infoBanner = reportedAt

	string replayStatus = ""
	int dlState = NSDemoDownloadGetState()
	bool hasActiveDownloadStatus = ( NSDemoDownloadGetMatchId() == file.histMatchId ) && ( dlState == 1 || dlState == 2 || dlState == 3 || dlState == 5 )
	if ( hasActiveDownloadStatus )
	{
		if ( dlState == 1 )
			replayStatus = Localize( "#ELO_SB_REPLAY_REQUESTING" )
		else if ( dlState == 2 )
			replayStatus = Localize( "#ELO_SB_REPLAY_DOWNLOADING", NSDemoDownloadGetProgress() )
		else if ( dlState == 3 )
			replayStatus = Localize( "#ELO_SB_REPLAY_VERIFYING" )
		else if ( dlState == 5 )
		{
			string dlErr = NSDemoDownloadGetError()
			replayStatus = dlErr != "" ? dlErr : Localize( "#ELO_SB_REPLAY_FAILED" )
		}
	}
	else if ( NSMatchScoreboardHasLocalDemo() )
	{
		replayStatus = Localize( "#ELO_SB_REPLAY_CACHED" )
	}
	else if ( NSMatchScoreboardHasDemo() )
	{
		int bytes = NSMatchScoreboardGetDemoSizeBytes()
		if ( bytes > 0 )
		{
			int tenthsMb = maxint( 1, int( floor( float( bytes ) * 10.0 / 1048576.0 + 0.5 ) ) )
			string sizeText = format( "%d.%d MB", tenthsMb / 10, tenthsMb % 10 )
			replayStatus = Localize( "#ELO_SB_REPLAY_AVAILABLE", sizeText )
		}
		else
		{
			replayStatus = Localize( "#ELO_SB_WATCH_REPLAY" )
		}
	}

	if ( replayStatus != "" )
	{
		if ( vm.infoBanner != "" )
			vm.infoBanner += "   •   " + replayStatus
		else
			vm.infoBanner = replayStatus
	}

	vm.myXuid = file.histFocusUserId != "" ? file.histFocusUserId : NSGetClientUid()
	vm.winningTeamOverride = NSMatchScoreboardGetWinningTeam()
	vm.showEloColumns = true
	if ( !NSMatchScoreboardIsRated() )
		vm.eloStatusText = Localize( "#ELO_SB_UNRATED" )

	bool isFfa = ( vm.gameModeString == "ffa" )
	int count = NSMatchScoreboardGetPlayerCount()

	if ( isFfa )
	{
		vm.hasTeams = false
		ScoreboardViewTeam ffaTeam
		ffaTeam.maxTeamSize = maxint( 8, count )

		for ( int i = 0; i < count; i++ )
		{
			ScoreboardViewPlayer p
			string clan = NSMatchScoreboardGetPlayerClanTag( i )
			string pName = NSMatchScoreboardGetPlayerName( i )
			if ( pName == "" )
				pName = NSMatchScoreboardGetPlayerUserId( i )
			p.name = ( clan != "" ) ? ( "[" + clan + "] " + pName ) : pName
			p.xuid = NSMatchScoreboardGetPlayerUserId( i )
			p.callsignIconIndex = NSMatchScoreboardGetPlayerCallsignIcon( i )
			p.scores = ExtractHistoricalPlayerColumns( vm.gameModeString, i )
			p.sortKey = p.scores.len() > 0 ? p.scores[0] : NSMatchScoreboardGetPlayerScore( i )

			if ( NSMatchScoreboardPlayerHasElo( i ) )
			{
				p.elo.hasElo = true
				p.elo.pr = SbRoundFloatToInt( NSMatchScoreboardGetPlayerPR( i ) )
				p.elo.eloAfter = SbRoundFloatToInt( NSMatchScoreboardGetPlayerEloAfter( i ) )
				p.elo.eloDelta = SbRoundFloatToInt( NSMatchScoreboardGetPlayerEloDelta( i ) )
			}

			ffaTeam.players.append( p )
		}
		ffaTeam.players.sort( CompareViewPlayersDesc )
		vm.teamsData[0] <- ffaTeam
	}
	else
	{
		vm.hasTeams = true
		ScoreboardViewTeam imcTeam
		imcTeam.score = NSMatchScoreboardGetTeamScore( TEAM_IMC )
		imcTeam.maxTeamSize = 6

		ScoreboardViewTeam milTeam
		milTeam.score = NSMatchScoreboardGetTeamScore( TEAM_MILITIA )
		milTeam.maxTeamSize = 6

		vm.myTeam = TEAM_MILITIA
		for ( int i = 0; i < count; i++ )
		{
			int team = NSMatchScoreboardGetPlayerTeam( i )
			if ( team != TEAM_IMC && team != TEAM_MILITIA )
				continue

			ScoreboardViewPlayer p
			string clan = NSMatchScoreboardGetPlayerClanTag( i )
			string pName = NSMatchScoreboardGetPlayerName( i )
			if ( pName == "" )
				pName = NSMatchScoreboardGetPlayerUserId( i )
			p.name = ( clan != "" ) ? ( "[" + clan + "] " + pName ) : pName
			p.xuid = NSMatchScoreboardGetPlayerUserId( i )
			p.callsignIconIndex = NSMatchScoreboardGetPlayerCallsignIcon( i )
			p.scores = ExtractHistoricalPlayerColumns( vm.gameModeString, i )
			p.sortKey = p.scores.len() > 0 ? p.scores[0] : NSMatchScoreboardGetPlayerScore( i )

			if ( NSMatchScoreboardPlayerHasElo( i ) )
			{
				p.elo.hasElo = true
				p.elo.pr = SbRoundFloatToInt( NSMatchScoreboardGetPlayerPR( i ) )
				p.elo.eloAfter = SbRoundFloatToInt( NSMatchScoreboardGetPlayerEloAfter( i ) )
				p.elo.eloDelta = SbRoundFloatToInt( NSMatchScoreboardGetPlayerEloDelta( i ) )
			}

			if ( p.xuid == vm.myXuid )
				vm.myTeam = team

			if ( team == TEAM_IMC )
				imcTeam.players.append( p )
			else if ( team == TEAM_MILITIA )
				milTeam.players.append( p )
		}

		imcTeam.players.sort( CompareViewPlayersDesc )
		milTeam.players.sort( CompareViewPlayersDesc )

		int teamCap = maxint( 6, maxint( imcTeam.players.len(), milTeam.players.len() ) )
		if ( vm.gameModeString == "coliseum" )
			teamCap = maxint( 1, maxint( imcTeam.players.len(), milTeam.players.len() ) )
		imcTeam.maxTeamSize = teamCap
		milTeam.maxTeamSize = teamCap

		vm.teamsData[TEAM_IMC] <- imcTeam
		vm.teamsData[TEAM_MILITIA] <- milTeam
	}

	return vm
}

void function RefreshHistoricalScoreboardMenu( bool shouldFocus = false )
{
	if ( !file.histOpen )
		return

	ScoreboardWidgets w = file.histWidgets
	bool loading = NSMatchScoreboardIsLoading()
	bool unsupported = NSMatchScoreboardIsUnsupported()
	string err = NSMatchScoreboardGetError()

	if ( loading || unsupported || err != "" || !NSMatchScoreboardHasData() )
	{
		HideScoreboardContent( w )

		var modeAndMapRui = Hud_GetRui( w.modeAndMap )
		string modeDisplay = file.histFallbackMode
		try { modeDisplay = GetGameModeDisplayName( SbNormalizeGameModeToken( file.histFallbackMode ) ) } catch ( modeEx ) {}
		string mapDisplay = file.histFallbackMap
		try { mapDisplay = GetMapDisplayNameAllCaps( file.histFallbackMap ) } catch ( mapEx ) {}
		RuiSetString( modeAndMapRui, "mode", modeDisplay )
		RuiSetString( modeAndMapRui, "map", mapDisplay )

		if ( file.histFallbackTime != "" )
		{
			Hud_SetText( w.matchInfoBanner, file.histFallbackTime )
			Hud_SetVisible( w.matchInfoBanner, true )
		}
		else
		{
			Hud_SetVisible( w.matchInfoBanner, false )
		}

		if ( loading )
			Hud_SetText( w.loadingLabel, Localize( "#ELO_SB_LOADING" ) )
		else if ( unsupported )
			Hud_SetText( w.loadingLabel, Localize( "#ELO_SB_UNSUPPORTED" ) )
		else
			Hud_SetText( w.loadingLabel, Localize( "#ELO_SB_LOAD_FAILED" ) )

		Hud_SetVisible( w.loadingLabel, true )
		return
	}

	ScoreboardViewModel vm = BuildHistoricalViewModel()
	RenderScoreboardWidgets( w, vm, false )
	if ( ( shouldFocus || file.histNeedsInitialFocus ) && Hud_IsEnabled( w.rows[0] ) )
	{
		Hud_SetFocused( w.rows[0] )
		file.histNeedsInitialFocus = false
	}
}

// ============================================================================
// Shared Row Activation & Footer
// ============================================================================

void function SetMatchingEloRowFocus( var button, bool focused )
{
	int idx = file.postGameWidgets.rows.find( button )
	if ( idx >= 0 && idx < file.postGameWidgets.eloRows.len() )
	{
		var eloRow = file.postGameWidgets.eloRows[idx]
		if ( Hud_IsVisible( eloRow ) )
			RuiSetBool( Hud_GetRui( Hud_GetChild( eloRow, "Bg" ) ), "isFocused", focused )
		return
	}

	idx = file.histWidgets.rows.find( button )
	if ( idx >= 0 && idx < file.histWidgets.eloRows.len() )
	{
		var eloRow = file.histWidgets.eloRows[idx]
		if ( Hud_IsVisible( eloRow ) )
			RuiSetBool( Hud_GetRui( Hud_GetChild( eloRow, "Bg" ) ), "isFocused", focused )
	}
}

void function OnPostGameScoreboardRow_GetFocus( var button )
{
	SetMatchingEloRowFocus( button, true )
}

void function OnPostGameScoreboardRow_LoseFocus( var button )
{
	SetMatchingEloRowFocus( button, false )
}

void function OnPostGameScoreboardRow_Activate( var button )
{
	string xuid = ""
	int idx = file.postGameWidgets.rows.find( button )
	if ( idx >= 0 && idx < file.postGameWidgets.rowXuids.len() )
	{
		xuid = file.postGameWidgets.rowXuids[idx]
	}
	else
	{
		idx = file.histWidgets.rows.find( button )
		if ( idx >= 0 && idx < file.histWidgets.rowXuids.len() )
			xuid = file.histWidgets.rowXuids[idx]
	}

	if ( xuid != "" )
	{
		#if PC_PROG
			if ( Origin_IsOverlayAvailable() )
				ShowPlayerProfileCardForUID( xuid )
		#else
			ShowPlayerProfileCardForUID( xuid )
		#endif
	}
}

bool function IsPostGameViewProfileValid()
{
	#if PC_PROG
		if ( !Origin_IsOverlayAvailable() )
			return false
	#endif

	return true
}
