untyped

global function AddNorthstarEloLeaderboardMenu
global function OpenNorthstarEloLeaderboardMenu

const int ELO_BOARD_PAGE_SIZE = 13
const int ELO_HISTORY_PAGE_SIZE = 11
const int ELO_PLACEMENT_MIN_GAMES = 5
const int ELO_MAX_MODE_OPTIONS = 10

const array<string> ELO_FALLBACK_MODE_TOKENS = [
	"aitdm",
	"tdm",
	"ps",
	"ctf",
	"cp",
	"lts",
	"ttdm",
	"ffa",
	"coliseum"
]

struct
{
	var menu
	array<var> modeOptionButtons
	array<var> boardRows
	array<var> rowButtons
	array<var> histLabels
	array<var> histButtons

	array<string> dropdownModes
	array<int> dropdownTotalCounts
	array<int> dropdownRankedCounts
	bool hasDbModes = false
	bool modeDropdownOpen = false
	bool autoSelectDbModePending = false

	bool isOpen = false
	bool showingPlayerDetail = false
	bool showUnranked = false
	string selectedModeToken = "aitdm"

	int boardOffset = 0
	int lastBoardRev = -1

	string detailUserId = ""
	string detailFallbackName = ""
	int historyOffset = 0
	int lastPlayerRev = -1
	int lastMatchEloRev = -1
} file

void function AddNorthstarEloLeaderboardMenu()
{
	AddMenu( "EloLeaderboardMenu", $"resource/ui/menus/ns_elo_leaderboard.menu", InitEloLeaderboardMenu, "#ELO_LEADERBOARD_TITLE" )
	AddNorthstarMatchScoreboardMenu()
}

void function OpenNorthstarEloLeaderboardMenu( var button )
{
	thread OpenLeaderboardNextFrame( uiGlobal.activeMenu )
}

// Do not tear down the current focus tree inside an input or console callback.
void function OpenLeaderboardNextFrame( var source )
{
	WaitFrame()
	var menu = GetMenu( "EloLeaderboardMenu" )
	if ( uiGlobal.activeMenu == source && source != menu && !file.isOpen )
		AdvanceMenu( menu )
}

void function InitEloLeaderboardMenu()
{
	file.menu = GetMenu( "EloLeaderboardMenu" )

	file.modeOptionButtons.clear()
	for ( int i = 0; i < ELO_MAX_MODE_OPTIONS; i++ )
	{
		var btn = Hud_GetChild( file.menu, "BtnModeOption" + i )
		AddButtonEventHandler( btn, UIE_CLICK, OnModeOptionClicked )
		file.modeOptionButtons.append( btn )
	}

	file.boardRows.clear()
	file.rowButtons.clear()
	for ( int i = 0; i < ELO_BOARD_PAGE_SIZE; i++ )
	{
		var panel = Hud_GetChild( file.menu, "BoardRow" + i )
		file.boardRows.append( panel )
		var btn = Hud_GetChild( panel, "Select" )
		Hud_Show( btn )
		AddButtonEventHandler( btn, UIE_CLICK, OnLeaderboardRowClicked )
		file.rowButtons.append( btn )
	}

	file.histLabels.clear()
	file.histButtons.clear()
	for ( int i = 0; i < ELO_HISTORY_PAGE_SIZE; i++ )
	{
		var panel = Hud_GetChild( file.menu, "HistoryRow" + i )
		file.histLabels.append( panel )
		var btn = Hud_GetChild( panel, "Select" )
		Hud_Show( btn )
		AddButtonEventHandler( btn, UIE_CLICK, OnHistoryRowClicked )
		file.histButtons.append( btn )
	}

	AddButtonEventHandler( Hud_GetChild( file.menu, "BtnModeDropdown" ), UIE_CLICK, OnModeDropdownClicked )
	AddButtonEventHandler( Hud_GetChild( file.menu, "ModeDropdownBackdrop" ), UIE_CLICK, OnModeDropdownBackdropClicked )
	AddButtonEventHandler( Hud_GetChild( file.menu, "BtnToggleUnranked" ), UIE_CLICK, OnToggleUnrankedClicked )
	AddButtonEventHandler( Hud_GetChild( file.menu, "BtnMyRating" ), UIE_CLICK, OnMyRatingClicked )
	AddButtonEventHandler( Hud_GetChild( file.menu, "BtnRefresh" ), UIE_CLICK, OnRefreshClicked )
	AddButtonEventHandler( Hud_GetChild( file.menu, "BtnBackToBoard" ), UIE_CLICK, OnBackToBoardClicked )
	AddButtonEventHandler( Hud_GetChild( file.menu, "BtnPrevPage" ), UIE_CLICK, OnPrevPageClicked )
	AddButtonEventHandler( Hud_GetChild( file.menu, "BtnNextPage" ), UIE_CLICK, OnNextPageClicked )

	AddMenuEventHandler( file.menu, eUIEvent.MENU_OPEN, OnEloMenuOpen )
	AddMenuEventHandler( file.menu, eUIEvent.MENU_CLOSE, OnEloMenuClose )
	AddMenuEventHandler( file.menu, eUIEvent.MENU_NAVIGATE_BACK, OnEloMenuNavigateBack )

	AddMenuFooterOption( file.menu, BUTTON_A, "#A_BUTTON_SELECT" )
	AddMenuFooterOption( file.menu, BUTTON_B, "#B_BUTTON_BACK", "#BACK" )

	RegisterSignal( "EloMenuClosed" )
}

string function GetSelectedModeToken()
{
	return file.selectedModeToken
}

string function GetModeLabel( string token )
{
	switch ( token )
	{
		case "aitdm":
			return Localize( "#GAMEMODE_AITDM" )
		case "aittdm":
			return Localize( "#ELO_MODE_AITTDM" )
		case "tdm":
			return Localize( "#GAMEMODE_TDM" )
		case "ps":
			return Localize( "#GAMEMODE_PS" )
		case "ctf":
			return Localize( "#GAMEMODE_CTF" )
		case "cp":
			return Localize( "#GAMEMODE_CP" )
		case "lts":
			return Localize( "#GAMEMODE_LTS" )
		case "ttdm":
			return Localize( "#GAMEMODE_TTDM" )
		case "ffa":
			return Localize( "#GAMEMODE_FFA" )
		case "coliseum":
			return Localize( "#GAMEMODE_COLISEUM" )
	}

	return token
}

int function GetSelectedModeTotalPlayers()
{
	if ( !file.hasDbModes )
		return 0
	int idx = file.dropdownModes.find( file.selectedModeToken )
	if ( idx < 0 || idx >= file.dropdownTotalCounts.len() )
		return 0
	return file.dropdownTotalCounts[ idx ]
}

int function RoundFloatToInt( float v )
{
	if ( v >= 0.0 )
		return int( v + 0.5 )
	return int( v - 0.5 )
}

string function FormatSignedDelta( float delta )
{
	int d = RoundFloatToInt( delta )
	if ( d >= 0 )
		return "+" + d
	return string( d )
}

bool function SyncDropdownModesFromState()
{
	int count = NSEloLeaderboardGetAvailableModeCount()
	if ( count > 0 )
	{
		file.dropdownModes.clear()
		file.dropdownTotalCounts.clear()
		file.dropdownRankedCounts.clear()

		int limit = minint( count, ELO_MAX_MODE_OPTIONS )
		for ( int i = 0; i < limit; i++ )
		{
			string token = NSEloLeaderboardGetAvailableModeToken( i )
			if ( token == "" )
				continue
			file.dropdownModes.append( token )
			file.dropdownTotalCounts.append( NSEloLeaderboardGetAvailableModeTotalPlayers( i ) )
			file.dropdownRankedCounts.append( NSEloLeaderboardGetAvailableModeRankedPlayers( i ) )
		}
		file.hasDbModes = ( file.dropdownModes.len() > 0 )

		if ( file.hasDbModes && file.autoSelectDbModePending && !file.showingPlayerDetail && !NSEloLeaderboardIsLoading() )
		{
			file.autoSelectDbModePending = false
			if ( file.dropdownModes.find( file.selectedModeToken ) < 0 )
			{
				file.selectedModeToken = file.dropdownModes[ 0 ]
				file.boardOffset = 0
				RequestCurrentViewData()
				file.lastBoardRev = NSEloLeaderboardGetRevision()
				return true
			}
		}
		return false
	}

	if ( file.dropdownModes.len() == 0 )
	{
		file.hasDbModes = false
		file.dropdownTotalCounts.clear()
		file.dropdownRankedCounts.clear()
		foreach ( token in ELO_FALLBACK_MODE_TOKENS )
			file.dropdownModes.append( token )
	}

	return false
}

void function UpdateModeDropdownVisuals()
{
	var dropBtn = Hud_GetChild( file.menu, "BtnModeDropdown" )
	string modeLabel = GetModeLabel( file.selectedModeToken )
	Hud_SetText( dropBtn, Localize( file.modeDropdownOpen ? "#ELO_MODE_DROPDOWN_OPEN" : "#ELO_MODE_DROPDOWN_CLOSED", modeLabel ) )
	Hud_SetSelected( dropBtn, file.modeDropdownOpen )

	var backdrop = Hud_GetChild( file.menu, "ModeDropdownBackdrop" )
	var bg = Hud_GetChild( file.menu, "ModeDropdownBg" )
	int visibleCount = minint( file.dropdownModes.len(), file.modeOptionButtons.len() )

	Hud_SetVisible( backdrop, file.modeDropdownOpen )
	Hud_SetVisible( bg, file.modeDropdownOpen && visibleCount > 0 )

	if ( file.modeDropdownOpen && visibleCount > 0 )
	{
		float scaleY = GetScreenSize()[ 1 ] / 1080.0
		Hud_SetHeight( bg, int( ( visibleCount * 40 + 10 ) * scaleY ) )
	}

	for ( int i = 0; i < file.modeOptionButtons.len(); i++ )
	{
		var optBtn = file.modeOptionButtons[ i ]
		if ( file.modeDropdownOpen && i < visibleCount )
		{
			string token = file.dropdownModes[ i ]
			string label = GetModeLabel( token )
			if ( file.hasDbModes && i < file.dropdownTotalCounts.len() )
			{
				int totalCnt = file.dropdownTotalCounts[ i ]
				int rankedCnt = file.dropdownRankedCounts[ i ]
				if ( file.showUnranked )
					label = format( "%s (%d)", label, totalCnt )
				else if ( rankedCnt == 0 && totalCnt > 0 )
					label = format( "%s (0 / %d)", label, totalCnt )
				else
					label = format( "%s (%d)", label, rankedCnt )
			}
			Hud_SetText( optBtn, label )
			Hud_SetSelected( optBtn, token == file.selectedModeToken )
			Hud_SetVisible( optBtn, true )
			Hud_SetEnabled( optBtn, true )
		}
		else
		{
			Hud_SetVisible( optBtn, false )
		}
	}
}

void function UpdateUnrankedToggleButton()
{
	var toggleBtn = Hud_GetChild( file.menu, "BtnToggleUnranked" )
	Hud_SetVisible( toggleBtn, !file.showingPlayerDetail )
	Hud_SetText( toggleBtn, Localize( file.showUnranked ? "#ELO_BTN_UNRANKED_ON" : "#ELO_BTN_UNRANKED_OFF" ) )
	Hud_SetSelected( toggleBtn, file.showUnranked )
}

void function CloseModeDropdown( bool restoreFocus = false )
{
	if ( !file.modeDropdownOpen )
		return

	file.modeDropdownOpen = false
	UpdateModeDropdownVisuals()
	RefreshRatingNavigation()
	if ( restoreFocus )
		Hud_SetFocused( Hud_GetChild( file.menu, "BtnModeDropdown" ) )
}

void function RequestCurrentViewData()
{
	string mode = GetSelectedModeToken()
	if ( file.showingPlayerDetail )
	{
		if ( file.detailUserId != "" )
			NSRequestPlayerElo( mode, file.detailUserId, file.historyOffset, ELO_HISTORY_PAGE_SIZE )
	}
	else
	{
		int minGames = file.showUnranked ? 0 : ELO_PLACEMENT_MIN_GAMES
		NSRequestEloLeaderboard( mode, file.boardOffset, ELO_BOARD_PAGE_SIZE, minGames )
	}
}

void function OnEloMenuOpen()
{
	file.isOpen = true
	file.modeDropdownOpen = false
	bool returningBack = ( uiGlobal.lastMenuNavDirection == MENU_NAV_BACK )

	if ( !returningBack )
	{
		file.showingPlayerDetail = false
		file.boardOffset = 0
		file.historyOffset = 0
		file.lastBoardRev = -1
		file.lastPlayerRev = -1
		file.lastMatchEloRev = -1
		file.autoSelectDbModePending = true

		// If we just came back from a rated match, preselect its game mode automatically.
		string lastMode = NSMatchEloGetGameMode()
		if ( lastMode != "" )
		{
			file.selectedModeToken = lastMode
			file.autoSelectDbModePending = false
		}

		SyncDropdownModesFromState()
		RequestCurrentViewData()
		RefreshUI()

		Hud_SetFocused( Hud_GetChild( file.menu, "BtnModeDropdown" ) )
	}
	else
	{
		if ( file.showingPlayerDetail && file.detailUserId == "" )
			file.showingPlayerDetail = false

		SyncDropdownModesFromState()
		RefreshUI()
	}

	Signal( uiGlobal.signalDummy, "EloMenuClosed" )
	thread EloMenuPollThread()
}

void function OnEloMenuClose()
{
	file.isOpen = false
	file.modeDropdownOpen = false
	Signal( uiGlobal.signalDummy, "EloMenuClosed" )
}

void function OnEloMenuNavigateBack()
{
	if ( file.modeDropdownOpen )
	{
		CloseModeDropdown( true )
		return
	}

	if ( file.showingPlayerDetail )
	{
		OnBackToBoardClicked( null )
		return
	}

	CloseActiveMenu()
}

void function EloMenuPollThread()
{
	Signal( uiGlobal.signalDummy, "EloMenuClosed" )
	EndSignal( uiGlobal.signalDummy, "EloMenuClosed" )

	while ( file.isOpen )
	{
		bool changed = false

		int bRev = NSEloLeaderboardGetRevision()
		if ( bRev != file.lastBoardRev )
		{
			file.lastBoardRev = bRev
			changed = true
		}

		int pRev = NSPlayerEloGetRevision()
		if ( pRev != file.lastPlayerRev )
		{
			file.lastPlayerRev = pRev
			changed = true
		}

		int mRev = NSMatchEloGetRevision()
		if ( mRev != file.lastMatchEloRev )
		{
			file.lastMatchEloRev = mRev
			changed = true
		}

		if ( NSGetActiveMatchId() != "" && NSMatchEloGetState() == 1 )
			NSMatchEloPollIfNeeded()

		if ( changed )
			RefreshUI()

		wait 0.1
	}
}

void function OnModeDropdownClicked( var button )
{
	if ( file.modeDropdownOpen )
	{
		CloseModeDropdown( true )
		return
	}

	SyncDropdownModesFromState()
	file.modeDropdownOpen = true
	UpdateModeDropdownVisuals()
	RefreshRatingNavigation()

	int visibleCount = minint( file.dropdownModes.len(), file.modeOptionButtons.len() )
	if ( visibleCount > 0 )
	{
		int focusIdx = file.dropdownModes.find( file.selectedModeToken )
		if ( focusIdx < 0 || focusIdx >= visibleCount )
			focusIdx = 0
		Hud_SetFocused( file.modeOptionButtons[ focusIdx ] )
	}
}

void function OnModeDropdownBackdropClicked( var button )
{
	CloseModeDropdown( true )
}

void function OnModeOptionClicked( var button )
{
	int idx = int( Hud_GetScriptID( button ) )
	if ( idx < 0 || idx >= file.dropdownModes.len() )
		return

	file.selectedModeToken = file.dropdownModes[ idx ]
	file.autoSelectDbModePending = false
	file.modeDropdownOpen = false
	file.boardOffset = 0
	file.historyOffset = 0
	RequestCurrentViewData()
	RefreshUI()
	Hud_SetFocused( Hud_GetChild( file.menu, "BtnModeDropdown" ) )
}

void function OnToggleUnrankedClicked( var button )
{
	CloseModeDropdown( false )
	file.showUnranked = !file.showUnranked
	file.boardOffset = 0
	RequestCurrentViewData()
	RefreshUI()
}

void function OnLeaderboardRowClicked( var button )
{
	if ( file.showingPlayerDetail || file.modeDropdownOpen )
		return

	int rowIdx = file.rowButtons.find( button )
	if ( rowIdx < 0 || rowIdx >= NSEloLeaderboardGetCount() )
		return

	string uid = NSEloLeaderboardGetUserId( rowIdx )
	if ( uid == "" )
		return

	file.detailUserId = uid
	file.detailFallbackName = NSEloLeaderboardGetName( rowIdx )
	file.showingPlayerDetail = true
	file.historyOffset = 0
	RequestCurrentViewData()
	RefreshUI()
	Hud_SetFocused( Hud_GetChild( file.menu, "BtnBackToBoard" ) )
}

void function OnMyRatingClicked( var button )
{
	CloseModeDropdown( false )
	string uid = NSGetClientUid()
	if ( uid == "" )
		return

	file.detailUserId = uid
	file.detailFallbackName = Localize( "#ELO_BTN_MY_RATING" )
	file.showingPlayerDetail = true
	file.historyOffset = 0
	RequestCurrentViewData()
	RefreshUI()
	Hud_SetFocused( Hud_GetChild( file.menu, "BtnBackToBoard" ) )
}

void function OnHistoryRowClicked( var button )
{
	if ( !file.showingPlayerDetail || file.modeDropdownOpen )
		return

	int rowIdx = file.histButtons.find( button )
	if ( rowIdx < 0 || rowIdx >= NSPlayerEloGetHistoryCount() )
		return

	string matchId = NSPlayerEloGetHistoryMatchId( rowIdx )
	if ( matchId == "" )
		return

	string mode = GetSelectedModeToken()
	string mapName = NSPlayerEloGetHistoryMap( rowIdx )
	string reportedAt = NSPlayerEloGetHistoryReportedAt( rowIdx )
	OpenHistoricalMatchScoreboard( matchId, mode, mapName, reportedAt, file.detailUserId )
}

void function OnRefreshClicked( var button )
{
	CloseModeDropdown( false )
	RequestCurrentViewData()
	RefreshUI()
}

void function OnBackToBoardClicked( var button )
{
	CloseModeDropdown( false )
	file.showingPlayerDetail = false
	file.historyOffset = 0
	RequestCurrentViewData()
	RefreshUI()
	Hud_SetFocused( Hud_GetChild( file.menu, "BtnModeDropdown" ) )
}

void function OnPrevPageClicked( var button )
{
	CloseModeDropdown( false )
	if ( file.showingPlayerDetail )
	{
		if ( file.historyOffset <= 0 )
			return
		file.historyOffset = maxint( 0, file.historyOffset - ELO_HISTORY_PAGE_SIZE )
	}
	else
	{
		if ( file.boardOffset <= 0 )
			return
		file.boardOffset = maxint( 0, file.boardOffset - ELO_BOARD_PAGE_SIZE )
	}

	RequestCurrentViewData()
	RefreshUI()
}

void function OnNextPageClicked( var button )
{
	CloseModeDropdown( false )
	if ( file.showingPlayerDetail )
	{
		int totalGames = NSPlayerEloHasPlayer() ? NSPlayerEloGetGames() : 0
		if ( file.historyOffset + ELO_HISTORY_PAGE_SIZE >= totalGames )
			return
		file.historyOffset += ELO_HISTORY_PAGE_SIZE
	}
	else
	{
		int totalPlayers = NSEloLeaderboardGetTotal()
		if ( file.boardOffset + ELO_BOARD_PAGE_SIZE >= totalPlayers )
			return
		file.boardOffset += ELO_BOARD_PAGE_SIZE
	}

	RequestCurrentViewData()
	RefreshUI()
}

void function UpdateStatusBanner()
{
	var banner = Hud_GetChild( file.menu, "LblStatusBanner" )
	string localUid = NSGetClientUid()
	string activeMatch = NSGetActiveMatchId()

	if ( activeMatch != "" && localUid != "" )
	{
		int st = NSMatchEloGetState()
		if ( st == 2 )
		{
			string summary = NSMatchEloGetFormatted( localUid )
			Hud_SetText( banner, Localize( "#ELO_LAST_MATCH_RESULT", summary ) )
			return
		}
		else if ( st == 1 )
		{
			Hud_SetText( banner, Localize( "#ELO_LAST_MATCH_PENDING" ) )
			return
		}
		else if ( st == 3 )
		{
			Hud_SetText( banner, Localize( "#ELO_LAST_MATCH_UNRATED" ) )
			return
		}
	}

	string modeLabel = GetModeLabel( file.selectedModeToken )
	if ( file.showingPlayerDetail )
	{
		bool canSelectMatch = !NSPlayerEloIsLoading() && NSPlayerEloGetError() == "" && NSPlayerEloHasPlayer() && NSPlayerEloGetHistoryCount() > 0
		Hud_SetText( banner, canSelectMatch ? Localize( "#ELO_SUBTITLE_HISTORY", modeLabel ) : modeLabel )
		return
	}
	bool canSelectPlayer = !NSEloLeaderboardIsLoading() && NSEloLeaderboardGetError() == "" && NSEloLeaderboardGetCount() > 0
	Hud_SetText( banner, canSelectPlayer ? Localize( "#ELO_SUBTITLE_MODE", modeLabel ) : modeLabel )
}

void function SetRatingCells( var panel, array<string> cells, int delta, int ratingColumn, bool mine = false, bool provisional = false )
{
	foreach ( i, value in cells )
	{
		var cell = Hud_GetChild( panel, "Cell" + i )
		Hud_SetText( cell, value )
		// Match menu_eog_scoreboard: highlight the score and only tint the local name.
		if ( mine && i == 1 )
			Hud_SetColor( cell, 254, 184, 0, 255 )
		else if ( provisional && ( i == 0 || i == 4 ) )
			Hud_SetColor( cell, 155, 178, 194, 255 )
		else if ( i == 6 && delta > 0 )
			Hud_SetColor( cell, 72, 214, 102, 255 )
		else if ( i == 6 && delta < 0 )
			Hud_SetColor( cell, 240, 66, 68, 255 )
		else if ( i == 1 || i == ratingColumn )
			Hud_SetColor( cell, 230, 230, 230, 255 )
		else
			Hud_SetColor( cell, 185, 185, 185, 255 )
	}
	Hud_Show( panel )
}

// Only include visible rows and available page controls in the focus path.
void function RefreshRatingNavigation()
{
	if ( file.modeDropdownOpen )
	{
		int visibleCount = minint( file.dropdownModes.len(), file.modeOptionButtons.len() )
		for ( int i = 0; i < visibleCount; i++ )
		{
			var opt = file.modeOptionButtons[ i ]
			var upOpt = file.modeOptionButtons[ i == 0 ? visibleCount - 1 : i - 1 ]
			var downOpt = file.modeOptionButtons[ i + 1 == visibleCount ? 0 : i + 1 ]
			opt.SetNavUp( upOpt )
			opt.SetNavDown( downOpt )
			opt.SetNavLeft( opt )
			opt.SetNavRight( opt )
		}
		return
	}

	var modeBtn = Hud_GetChild( file.menu, "BtnModeDropdown" )
	var toggleBtn = Hud_GetChild( file.menu, "BtnToggleUnranked" )
	var mine = Hud_GetChild( file.menu, "BtnMyRating" )
	var refresh = Hud_GetChild( file.menu, "BtnRefresh" )
	var prev = Hud_GetChild( file.menu, "BtnPrevPage" )
	var next = Hud_GetChild( file.menu, "BtnNextPage" )

	array<var> toolbar = [ modeBtn ]
	if ( Hud_IsVisible( toggleBtn ) )
		toolbar.append( toggleBtn )
	if ( Hud_IsEnabled( mine ) )
		toolbar.append( mine )
	toolbar.append( refresh )

	array<var> bodyPath = []
	if ( file.showingPlayerDetail )
	{
		bodyPath.append( Hud_GetChild( file.menu, "BtnBackToBoard" ) )
		foreach ( i, panel in file.histLabels )
			if ( Hud_IsVisible( panel ) )
				bodyPath.append( file.histButtons[ i ] )
	}
	else
	{
		foreach ( i, panel in file.boardRows )
			if ( Hud_IsVisible( panel ) )
				bodyPath.append( file.rowButtons[ i ] )
	}
	if ( Hud_IsEnabled( prev ) )
		bodyPath.append( prev )
	if ( Hud_IsEnabled( next ) )
		bodyPath.append( next )

	var firstBody = bodyPath.len() > 0 ? bodyPath[ 0 ] : modeBtn
	var lastBody = bodyPath.len() > 0 ? bodyPath.top() : modeBtn

	foreach ( i, button in toolbar )
	{
		button.SetNavLeft( toolbar[ i == 0 ? toolbar.len() - 1 : i - 1 ] )
		button.SetNavRight( toolbar[ i + 1 == toolbar.len() ? 0 : i + 1 ] )
		button.SetNavUp( lastBody )
		button.SetNavDown( firstBody )
	}

	foreach ( i, button in bodyPath )
	{
		button.SetNavUp( i == 0 ? modeBtn : bodyPath[ i - 1 ] )
		button.SetNavDown( i + 1 == bodyPath.len() ? modeBtn : bodyPath[ i + 1 ] )
	}

	Hud_SetVisible( prev, Hud_IsEnabled( prev ) )
	Hud_SetVisible( next, Hud_IsEnabled( next ) )
	prev.SetNavRight( Hud_IsEnabled( next ) ? next : prev )
	next.SetNavLeft( Hud_IsEnabled( prev ) ? prev : next )
}

void function RefreshLeaderboardView()
{
	Hud_SetVisible( Hud_GetChild( file.menu, "BoardHeader" ), true )
	Hud_SetVisible( Hud_GetChild( file.menu, "LblPlayerHeader" ), false )
	Hud_SetVisible( Hud_GetChild( file.menu, "LblPlayerStats" ), false )
	Hud_SetVisible( Hud_GetChild( file.menu, "BtnBackToBoard" ), false )
	Hud_SetVisible( Hud_GetChild( file.menu, "HistoryHeader" ), false )
	for ( int i = 0; i < file.histLabels.len(); i++ )
		Hud_SetVisible( file.histLabels[ i ], false )

	var emptyLbl = Hud_GetChild( file.menu, "LblBoardEmpty" )
	var prevBtn = Hud_GetChild( file.menu, "BtnPrevPage" )
	var nextBtn = Hud_GetChild( file.menu, "BtnNextPage" )
	var pageLbl = Hud_GetChild( file.menu, "LblPageInfo" )

	bool loading = NSEloLeaderboardIsLoading()
	string err = NSEloLeaderboardGetError()
	int count = NSEloLeaderboardGetCount()
	int total = NSEloLeaderboardGetTotal()

	if ( loading )
	{
		for ( int i = 0; i < file.boardRows.len(); i++ )
			Hud_SetVisible( file.boardRows[ i ], false )
		Hud_SetText( emptyLbl, Localize( "#ELO_LOADING" ) )
		Hud_SetVisible( emptyLbl, true )
		Hud_SetEnabled( prevBtn, false )
		Hud_SetEnabled( nextBtn, false )
		Hud_SetText( pageLbl, "" )
		return
	}

	if ( err != "" )
	{
		for ( int i = 0; i < file.boardRows.len(); i++ )
			Hud_SetVisible( file.boardRows[ i ], false )
		Hud_SetText( emptyLbl, Localize( "#ELO_LOAD_FAILED" ) )
		Hud_SetVisible( emptyLbl, true )
		Hud_SetEnabled( prevBtn, false )
		Hud_SetEnabled( nextBtn, false )
		Hud_SetText( pageLbl, "" )
		return
	}

	if ( count <= 0 )
	{
		for ( int i = 0; i < file.boardRows.len(); i++ )
			Hud_SetVisible( file.boardRows[ i ], false )
		if ( !file.showUnranked && GetSelectedModeTotalPlayers() > 0 )
			Hud_SetText( emptyLbl, Localize( "#ELO_NO_RANKED_PLAYERS" ) )
		else
			Hud_SetText( emptyLbl, Localize( "#ELO_NO_PLAYERS" ) )
		Hud_SetVisible( emptyLbl, true )
		Hud_SetEnabled( prevBtn, file.boardOffset > 0 )
		Hud_SetEnabled( nextBtn, false )
		Hud_SetText( pageLbl, Localize( "#ELO_PAGE_EMPTY" ) )
		return
	}

	Hud_SetVisible( emptyLbl, false )

	for ( int i = 0; i < file.boardRows.len(); i++ )
	{
		var btn = file.boardRows[ i ]
		if ( i < count )
		{
			int rank = NSEloLeaderboardGetRank( i )
			string name = NSEloLeaderboardGetName( i )
			if ( name == "" )
				name = "—"
			int elo = RoundFloatToInt( NSEloLeaderboardGetElo( i ) )
			int sigma = RoundFloatToInt( NSEloLeaderboardGetSigma( i ) )
			int games = NSEloLeaderboardGetGames( i )
			int lastPr = RoundFloatToInt( NSEloLeaderboardGetLastPR( i ) )
			string lastDelta = FormatSignedDelta( NSEloLeaderboardGetLastDelta( i ) )

			bool provisional = ( games < ELO_PLACEMENT_MIN_GAMES )
			string rankStr = provisional ? format( "#%d [?]", rank ) : ( "#" + rank )
			string gamesStr = provisional ? format( "%d/%d", games, ELO_PLACEMENT_MIN_GAMES ) : string( games )

			array<string> cells = [ rankStr, name, string( elo ), string( sigma ), gamesStr, string( lastPr ), lastDelta ]
			SetRatingCells( btn, cells, RoundFloatToInt( NSEloLeaderboardGetLastDelta( i ) ), 2, NSEloLeaderboardGetUserId( i ) == NSGetClientUid(), provisional )
		}
		else
		{
			Hud_SetVisible( btn, false )
		}
	}

	int curPage = ( file.boardOffset / ELO_BOARD_PAGE_SIZE ) + 1
	int totalPages = maxint( 1, ( total + ELO_BOARD_PAGE_SIZE - 1 ) / ELO_BOARD_PAGE_SIZE )
	Hud_SetEnabled( prevBtn, file.boardOffset > 0 )
	Hud_SetEnabled( nextBtn, file.boardOffset + ELO_BOARD_PAGE_SIZE < total )
	Hud_SetText( pageLbl, Localize( "#ELO_PAGE_STATUS", curPage, totalPages, total ) )
}

void function RefreshPlayerDetailView()
{
	Hud_SetVisible( Hud_GetChild( file.menu, "BoardHeader" ), false )
	for ( int i = 0; i < file.boardRows.len(); i++ )
		Hud_SetVisible( file.boardRows[ i ], false )

	var pHeader = Hud_GetChild( file.menu, "LblPlayerHeader" )
	var pStats = Hud_GetChild( file.menu, "LblPlayerStats" )
	var backBtn = Hud_GetChild( file.menu, "BtnBackToBoard" )
	var hHeader = Hud_GetChild( file.menu, "HistoryHeader" )
	var emptyLbl = Hud_GetChild( file.menu, "LblBoardEmpty" )
	var prevBtn = Hud_GetChild( file.menu, "BtnPrevPage" )
	var nextBtn = Hud_GetChild( file.menu, "BtnNextPage" )
	var pageLbl = Hud_GetChild( file.menu, "LblPageInfo" )

	Hud_SetVisible( pHeader, true )
	Hud_SetVisible( pStats, true )
	Hud_SetVisible( backBtn, true )
	Hud_SetVisible( hHeader, true )

	bool loading = NSPlayerEloIsLoading()
	string err = NSPlayerEloGetError()
	string modeLabel = GetModeLabel( file.selectedModeToken )

	if ( loading )
	{
		Hud_SetText( pHeader, ( file.detailFallbackName != "" ? file.detailFallbackName : "—" ) + " - " + modeLabel )
		Hud_SetText( pStats, Localize( "#ELO_LOADING" ) )
		for ( int i = 0; i < file.histLabels.len(); i++ )
			Hud_SetVisible( file.histLabels[ i ], false )
		Hud_SetVisible( emptyLbl, false )
		Hud_SetEnabled( prevBtn, false )
		Hud_SetEnabled( nextBtn, false )
		Hud_SetText( pageLbl, "" )
		return
	}

	if ( err != "" )
	{
		Hud_SetText( pHeader, ( file.detailFallbackName != "" ? file.detailFallbackName : "—" ) + " - " + modeLabel )
		Hud_SetText( pStats, Localize( "#ELO_LOAD_FAILED" ) )
		for ( int i = 0; i < file.histLabels.len(); i++ )
			Hud_SetVisible( file.histLabels[ i ], false )
		Hud_SetVisible( emptyLbl, false )
		Hud_SetEnabled( prevBtn, false )
		Hud_SetEnabled( nextBtn, false )
		Hud_SetText( pageLbl, "" )
		return
	}

	if ( !NSPlayerEloHasPlayer() )
	{
		string displayName = file.detailFallbackName != "" ? file.detailFallbackName : "—"
		Hud_SetText( pHeader, displayName + " - " + modeLabel )
		Hud_SetText( pStats, Localize( "#ELO_PLAYER_UNRATED" ) )
		for ( int i = 0; i < file.histLabels.len(); i++ )
			Hud_SetVisible( file.histLabels[ i ], false )
		Hud_SetText( emptyLbl, Localize( "#ELO_NO_HISTORY" ) )
		Hud_SetVisible( emptyLbl, true )
		Hud_SetEnabled( prevBtn, false )
		Hud_SetEnabled( nextBtn, false )
		Hud_SetText( pageLbl, "" )
		return
	}

	string pName = NSPlayerEloGetName()
	if ( pName == "" )
		pName = file.detailFallbackName != "" ? file.detailFallbackName : "—"

	int rank = NSPlayerEloGetRank()
	int elo = RoundFloatToInt( NSPlayerEloGetElo() )
	int sigma = RoundFloatToInt( NSPlayerEloGetSigma() )
	int totalGames = NSPlayerEloGetGames()
	int lastPr = RoundFloatToInt( NSPlayerEloGetLastPR() )
	string lastDelta = FormatSignedDelta( NSPlayerEloGetLastDelta() )
	bool provisional = ( totalGames < ELO_PLACEMENT_MIN_GAMES )

	if ( provisional )
	{
		// GetPlayerElo reports rank 0 until placement games are done; "[?]" marks an unranked player.
		string rankStr = rank > 0 ? format( "#%d [?]", rank ) : "[?]"
		Hud_SetText( pHeader, format( "%s (%s) - %s", pName, rankStr, modeLabel ) )
		Hud_SetText(
			pStats,
			format( "Elo: %d (±%d)      %s: %d/%d      PR: %d (%s)", elo, sigma, Localize( "#ELO_LABEL_GAMES" ), totalGames, ELO_PLACEMENT_MIN_GAMES, lastPr, lastDelta )
		)
	}
	else
	{
		string rankStr = rank > 0 ? ( "#" + rank ) : "—"
		Hud_SetText( pHeader, format( "%s (%s) - %s", pName, rankStr, modeLabel ) )
		Hud_SetText(
			pStats,
			format( "Elo: %d (±%d)      %s: %d      PR: %d (%s)", elo, sigma, Localize( "#ELO_LABEL_GAMES" ), totalGames, lastPr, lastDelta )
		)
	}

	int hCount = NSPlayerEloGetHistoryCount()
	if ( hCount <= 0 )
	{
		for ( int i = 0; i < file.histLabels.len(); i++ )
			Hud_SetVisible( file.histLabels[ i ], false )
		Hud_SetText( emptyLbl, Localize( "#ELO_NO_HISTORY" ) )
		Hud_SetVisible( emptyLbl, true )
	}
	else
	{
		Hud_SetVisible( emptyLbl, false )
		for ( int i = 0; i < file.histLabels.len(); i++ )
		{
			var lbl = file.histLabels[ i ]
			if ( i < hCount )
			{
				string ts = NSPlayerEloGetHistoryReportedAt( i )
				string mapName = NSPlayerEloGetHistoryMap( i )
				int place = NSPlayerEloGetHistoryPlacement( i )
				int pr = RoundFloatToInt( NSPlayerEloGetHistoryPR( i ) )
				int beforeElo = RoundFloatToInt( NSPlayerEloGetHistoryEloBefore( i ) )
				int afterElo = RoundFloatToInt( NSPlayerEloGetHistoryEloAfter( i ) )
				string deltaStr = FormatSignedDelta( NSPlayerEloGetHistoryEloDelta( i ) )

				string mapLabel = Localize( GetMapDisplayName( mapName ) )
				if ( mapLabel == "" || mapLabel == GetMapDisplayName( mapName ) )
					mapLabel = mapName
				array<string> cells = [ ts, mapLabel, "#" + place, string( pr ), string( beforeElo ), string( afterElo ), deltaStr ]
				SetRatingCells( lbl, cells, RoundFloatToInt( NSPlayerEloGetHistoryEloDelta( i ) ), 5 )
			}
			else
			{
				Hud_SetVisible( lbl, false )
			}
		}
	}

	int curPage = ( file.historyOffset / ELO_HISTORY_PAGE_SIZE ) + 1
	int totalPages = maxint( 1, ( totalGames + ELO_HISTORY_PAGE_SIZE - 1 ) / ELO_HISTORY_PAGE_SIZE )
	Hud_SetEnabled( prevBtn, file.historyOffset > 0 )
	Hud_SetEnabled( nextBtn, file.historyOffset + ELO_HISTORY_PAGE_SIZE < totalGames )
	Hud_SetText( pageLbl, Localize( "#ELO_HISTORY_PAGE_STATUS", curPage, totalPages, totalGames ) )
}

void function RefreshUI()
{
	if ( !file.isOpen )
		return

	SyncDropdownModesFromState()
	UpdateModeDropdownVisuals()
	UpdateUnrankedToggleButton()
	UpdateStatusBanner()
	Hud_SetEnabled( Hud_GetChild( file.menu, "BtnMyRating" ), NSGetClientUid() != "" )

	if ( file.showingPlayerDetail )
		RefreshPlayerDetailView()
	else
		RefreshLeaderboardView()
	RefreshRatingNavigation()
}
