global function AddNSFindGameMenu
global function NSFindGame_IsAvailable
global function NSFindGame_SetModeInfo

// Find Game: the page is ultralight/gameui/find_game.html. This script lists the modes, runs the choice and keeps the
// page in step with the game. When Ultralight is not available the original mixtape menu is used instead.
//
// A new mode needs no work here: every playlist in the server catalog, or visible in playlists_v2.txt, gets a card. The
// official (pvp) modes that can be searched together share one card.
// Optional playlist vars: menu_category (pvp, coop, community, private), menu_group + menu_variant (cards with the same
// group become one card with a choice, like Frontier Defense difficulties), image (name of an existing playlist whose picture is used).
// Mods can set the same from script with NSFindGame_SetModeInfo.

const string FIND_GAME_MENU = "NSFindGameMenu"
const string FIND_GAME_PAGE = "gameui/find_game.html"
const int PAGE_INPUT_NONE = 0
const int PAGE_INPUT_MOUSE = 2 // keys and controller go through the menu, so back, console and binds keep working

const int MAX_SCENES = 6

const int PLACEMENT_CHECKLIST = 0

struct FGMode
{
	string name
	string title
	string desc
	string note
	string imageOverride
	bool solo
	bool serverLocked
	bool doubleXP
	int searching = -1
	int slot
}

struct
{
	var menu
	var lockProxy
	bool pageFailed = false
	bool threadRunning = false
	bool ready = false
	bool visible = false
	bool transitionQueued = false
	string lastState = ""
	string mixArt = ""
	table<string, string> category
	table<string, asset> image
	table<string, string> artCache // resolved once per opening; textures stay loaded while the lobby is
	table<string, string> iconCache
	table<string, array> sceneCache
} file

const array<string> FD_MODES = [ "fd_easy", "fd", "fd_normal", "fd_hard", "fd_master", "fd_insane" ]

// Modes of the original game; anything else that is not co-op is listed under community modes.
const array<string> OFFICIAL_MODES = [
	"aitdm", "aittdm", "at", "cp", "ctf", "lts", "tdm", "ps", "ffa", "coliseum", "lf", "speedball", "ttdm", "mfd",
	"angel_city_247", "varietypack", "fnf"
]

void function AddNSFindGameMenu()
{
	AddMenu( FIND_GAME_MENU, $"resource/ui/menus/ns_find_game.menu", InitNSFindGameMenu )
}

void function InitNSFindGameMenu()
{
	RegisterSignal( "StopFindGamePage" )
	NSUiClosePage() // a page left over from before a level change

	file.menu = GetMenu( FIND_GAME_MENU )
	file.lockProxy = Hud_GetChild( file.menu, "LockProxy" )

	AddMenuEventHandler( file.menu, eUIEvent.MENU_OPEN, OnFindGame_Open )
	AddMenuEventHandler( file.menu, eUIEvent.MENU_CLOSE, OnFindGame_Close )
	AddMenuFooterOption( file.menu, BUTTON_B, "#B_BUTTON_BACK", "#BACK" )
	RegisterPageKeys()
}

bool function NSFindGame_IsAvailable()
{
	return !file.pageFailed && file.menu != null && GetConVarBool( "ns_find_game_page" )
}

// For mods: put a playlist in a category (pvp, coop, community, private) and give it a picture that is loaded in the lobby.
void function NSFindGame_SetModeInfo( string playlistName, string category, asset image = $"" )
{
	if ( category != "" )
		file.category[ playlistName ] <- category
	if ( image != $"" )
		file.image[ playlistName ] <- image
}

////////////////////////////////
// Modes

array<FGMode> function GetModes()
{
	array<FGMode> modes
	bool hasPrivateMatch = false

	if ( NSHasServerMatchmakingPlaylists() )
	{
		int count = NSGetServerMatchmakingPlaylistCount()
		for ( int i = 0; i < count; i++ )
		{
			FGMode mode
			mode.name = NSGetServerMatchmakingPlaylistName( i )
			if ( mode.name == "" )
				continue
			int placement = NSGetServerMatchmakingPlaylistPlacement( i )
			int slot = NSGetServerMatchmakingPlaylistSlot( i )
			mode.solo = placement != PLACEMENT_CHECKLIST
			mode.slot = (slot < 0 ? 50 : slot) + maxint( 0, placement ) * 100
			mode.title = NSGetServerMatchmakingPlaylistTitle( i )
			mode.desc = NSGetServerMatchmakingPlaylistDescription( i )
			mode.note = NSGetServerMatchmakingPlaylistPromoNote( i )
			mode.imageOverride = NSGetServerMatchmakingPlaylistImage( i )
			mode.serverLocked = NSGetServerMatchmakingPlaylistLocked( i )
			mode.doubleXP = NSGetServerMatchmakingPlaylistDoubleXP( i )
			mode.searching = NSGetServerMatchmakingPlaylistSearchingCount( i )
			modes.append( mode )
		}
	}
	else
	{
		int count = GetPlaylistCount()
		for ( int i = 0; i < count; i++ )
		{
			string name = string( GetPlaylistName( i ) )
			if ( GetPlaylistVarOrUseValue( name, "visible", "0" ) != "1" )
				continue
			int promoSlot = int( GetPlaylistVarOrUseValue( name, "mixtape_promo_slot", "-1" ) )
			int mixSlot = int( GetPlaylistVarOrUseValue( name, "mixtape_slot", "-1" ) )
			if ( promoSlot < 0 && mixSlot < 0 )
				continue
			FGMode mode
			mode.name = name
			mode.solo = mixSlot < 0
			mode.slot = mode.solo ? promoSlot + 100 : mixSlot
			mode.serverLocked = mode.solo && GetPlaylistVarOrUseValue( name, "mixtape_promo_islocked", "0" ) == "1"
			mode.doubleXP = GetPlaylistVarOrUseValue( name, "double_xp_enabled", "0" ) == "1"
			modes.append( mode )
		}
	}

	foreach ( FGMode mode in modes )
	{
		if ( mode.name == "private_match" )
		{
			mode.solo = true
			hasPrivateMatch = true
		}
		if ( mode.title == "" )
			mode.title = GetPlaylistVarOrUseValue( mode.name, "name", mode.name )
		if ( mode.desc == "" )
			mode.desc = GetPlaylistVarOrUseValue( mode.name, "description", "" )
		if ( mode.note == "" )
			mode.note = GetPlaylistVarOrUseValue( mode.name, "promo_note", "" )
	}

	// Custom rooms stay reachable whatever the server lists.
	if ( !hasPrivateMatch )
	{
		FGMode mode
		mode.name = "private_match"
		mode.solo = true
		mode.title = GetPlaylistVarOrUseValue( mode.name, "name", "#PL_private_match" )
		mode.desc = GetPlaylistVarOrUseValue( mode.name, "description", "" )
		mode.serverLocked = GetPlaylistVarOrUseValue( mode.name, "mixtape_promo_islocked", "0" ) == "1"
		modes.append( mode )
	}

	modes.sort( CompareModes )
	return modes
}

int function CompareModes( FGMode a, FGMode b )
{
	int rankA = CategoryRank( GetModeCategory( a.name ) )
	int rankB = CategoryRank( GetModeCategory( b.name ) )
	if ( rankA != rankB )
		return rankA < rankB ? -1 : 1
	if ( a.slot != b.slot )
		return a.slot < b.slot ? -1 : 1
	return 0
}

int function CategoryRank( string category )
{
	switch ( category )
	{
		case "pvp":
			return 0
		case "coop":
			return 1
		case "private":
			return 3
	}
	return 2
}

string function GetModeCategory( string name )
{
	if ( name in file.category )
		return file.category[ name ]
	string fromPlaylist = GetPlaylistVarOrUseValue( name, "menu_category", "" )
	if ( fromPlaylist != "" )
		return fromPlaylist
	if ( name == "private_match" )
		return "private"
	if ( name == "sp_coop" || FD_MODES.contains( name ) )
		return "coop"
	if ( OFFICIAL_MODES.contains( name ) )
		return "pvp"
	return "community"
}

string function GetModeArt( FGMode mode )
{
	if ( mode.name in file.artCache )
		return file.artCache[ mode.name ]
	string art = NSUiGetGameImage( GetModeImage( mode ) )
	file.artCache[ mode.name ] <- art
	return art
}

string function GetModeIcon( FGMode mode )
{
	if ( mode.name in file.iconCache )
		return file.iconCache[ mode.name ]

	string imageName = mode.imageOverride != "" ? mode.imageOverride : GetPlaylistVarOrUseValue( mode.name, "image", mode.name )
	var dataTable = GetDataTable( $"datatable/playlist_items.rpak" )
	int row = GetDataTableRowMatchingStringValue( dataTable, GetDataTableColumnByName( dataTable, "playlist" ), imageName )
	string icon = row == -1 ? "" : NSUiGetGameImage( GetDataTableAsset( dataTable, row, GetDataTableColumnByName( dataTable, "thumbnail" ) ) )
	file.iconCache[ mode.name ] <- icon
	return icon
}

asset function GetModeImage( FGMode mode )
{
	if ( mode.name in file.image )
		return file.image[ mode.name ]
	if ( mode.name == "sp_coop" && mode.imageOverride == "" )
		return $"rui/menu/gametype_select/pve_play_image"

	string imageName = mode.imageOverride != "" ? mode.imageOverride : GetPlaylistVarOrUseValue( mode.name, "image", mode.name )
	var dataTable = GetDataTable( $"datatable/playlist_items.rpak" )
	int row = GetDataTableRowMatchingStringValue( dataTable, GetDataTableColumnByName( dataTable, "playlist" ), imageName )
	if ( row == -1 )
		return $""
	return GetDataTableAsset( dataTable, row, GetDataTableColumnByName( dataTable, "image" ) )
}

// Pictures of the maps this mode is played on, for the large background.
array function GetModeScenes( FGMode mode )
{
	if ( mode.name in file.sceneCache )
		return file.sceneCache[ mode.name ]

	array<string> maps
	if ( mode.name == "sp_coop" )
		maps = [ "sp_crashsite", "sp_boomtown_start", "sp_hub_timeshift", "sp_beacon", "sp_tday", "sp_s2s", "sp_skyway_v1" ]
	else if ( mode.name != "private_match" )
	{
		int modeCount = GetPlaylistGamemodesCount( mode.name )
		for ( int i = 0; i < modeCount; i++ )
		{
			int mapCount = GetPlaylistGamemodeByIndexMapsCount( mode.name, i )
			for ( int m = 0; m < mapCount; m++ )
			{
				string mapName = GetPlaylistGamemodeByIndexMapByIndex( mode.name, i, m )
				if ( !maps.contains( mapName ) )
					maps.append( mapName )
			}
		}
	}

	array scenes = []
	int start = maxint( 0, mode.slot ) * 3 // neighbouring modes begin with different maps
	for ( int i = 0; i < maps.len() && scenes.len() < MAX_SCENES; i++ )
	{
		string scene = NSUiGetGameImage( GetMapImageForMapName( maps[ (start + i) % maps.len() ] ) )
		if ( scene != "" )
			scenes.append( scene )
	}
	file.sceneCache[ mode.name ] <- scenes
	return scenes
}

string function GetTeamText( string name )
{
	int players = GetMaxPlayersForPlaylistName( name )
	int teams = GetMaxTeamsForPlaylistName( name )
	if ( players <= 0 )
		return ""
	if ( teams == 2 && players % 2 == 0 && GetModeCategory( name ) != "coop" )
		return (players / 2) + "v" + (players / 2)
	return Localize( "#NS_FG_PLAYERS", string( players ) )
}

string function GetLockText( FGMode mode )
{
	if ( NSMatchmakingHasForfeitedMatch() )
		return Localize( "#NSCN_MATCH_IN_PROGRESS" )
	if ( AmIPartyMember() || !IsPartyLeader() || InPendingOpenInvite() )
		return Localize( "#MENU_ITEM_LOCKED" )
	if ( mode.serverLocked )
		return Localize( "#NS_FG_LOCKED_SERVER" )
	if ( mode.name == "private_match" )
	{
		if ( GetPartySize() > 1 )
			return Localize( "#NS_FG_LOCKED_PARTY" )
		if ( IsOpenInviteVisible() )
			return Localize( "#MENU_ITEM_LOCKED" )
		return ""
	}
	if ( !CanPlaylistFitMyParty( mode.name ) )
		return Localize( "#NS_FG_LOCKED_PARTY" )
	if ( PlaylistShouldShowAsLocked( mode.name ) )
	{
		string req = IsRefValid( mode.name ) ? GetItemUnlockReqText( mode.name ) : ""
		string localized = req != "" ? Localize( req ) : ""
		return localized != "" ? localized : Localize( "#MENU_ITEM_LOCKED" )
	}
	return ""
}

////////////////////////////////
// Ticks, shared with the original menu through match_mixtape_unchecked

array<string> function GetUnchecked()
{
	int versionNow = int( Code_GetCurrentPlaylistVarOrUseValue( "mixtape_checkbox_memory_version", "-1" ) )
	if ( GetConVarInt( "match_mixtape_unchecked_version" ) != versionNow )
		return []
	return split( GetConVarString( "match_mixtape_unchecked" ), "," )
}

void function SetUnchecked( array<string> names )
{
	SetConVarString( "match_mixtape_unchecked", ConvertStringArrayToCSS( names ) )
	SetConVarInt( "match_mixtape_unchecked_version", int( Code_GetCurrentPlaylistVarOrUseValue( "mixtape_checkbox_memory_version", "-1" ) ) )
	SetConVarInt( "match_mixtape_version", GetMixtapeMatchmakingVersion() ) // clears the lobby's "new" mark
}

void function ToggleMode( string name )
{
	bool known = false
	foreach ( FGMode mode in GetModes() )
	{
		if ( mode.name == name && !mode.solo )
		{
			known = true
			break
		}
	}
	if ( !known )
		return

	array<string> unchecked = GetUnchecked()
	int idx = unchecked.find( name )
	if ( idx >= 0 )
		unchecked.remove( idx )
	else
		unchecked.append( name )
	SetUnchecked( unchecked )
}

void function SetAllModes( bool on )
{
	array<string> unchecked = GetUnchecked()
	foreach ( FGMode mode in GetModes() )
	{
		int idx = unchecked.find( mode.name )
		if ( mode.solo || (idx < 0) == on )
			continue
		if ( on )
			unchecked.remove( idx )
		else
			unchecked.append( mode.name )
	}
	SetUnchecked( unchecked )
}

////////////////////////////////
// Page

string function BuildState()
{
	array<string> unchecked = GetUnchecked()
	array modeList = []
	string first = ""
	int total = 0
	bool hasSearchCounts = false
	bool missingSearchCounts = false
	entity player = GetUIPlayer()
	bool hasPersistence = IsValid( player ) && IsPersistenceAvailable()

	foreach ( FGMode mode in GetModes() )
	{
		string group = GetPlaylistVarOrUseValue( mode.name, "menu_group", FD_MODES.contains( mode.name ) ? "fd" : "" )
		string variant = GetPlaylistVarOrUseValue( mode.name, "menu_variant", "" )
		string abbr = GetPlaylistVarOrUseValue( mode.name, "abbreviation", "" )
		string lockText = GetLockText( mode )
		if ( first == "" && lockText == "" && (mode.note != "" || mode.doubleXP) )
			first = mode.name
		if ( mode.searching >= 0 )
		{
			hasSearchCounts = true
			total += mode.searching
		}
		else if ( mode.name != "private_match" )
		{
			missingSearchCounts = true
		}

		table entry = {}
		entry.name <- mode.name
		entry.title <- Localize( mode.title )
		entry.abbr <- abbr == "" ? "" : Localize( abbr )
		entry.desc <- mode.desc == "" ? "" : Localize( mode.desc )
		entry.note <- mode.note == "" ? "" : Localize( mode.note )
		entry.cat <- GetModeCategory( mode.name )
		entry.team <- GetTeamText( mode.name )
		entry.group <- group
		entry.variant <- variant == "" ? "" : Localize( variant )
		entry.art <- GetModeArt( mode )
		entry.icon <- GetModeIcon( mode )
		entry.scenes <- GetModeScenes( mode )
		entry.solo <- mode.solo
		entry.checked <- !unchecked.contains( mode.name )
		entry.locked <- lockText != ""
		entry.lockText <- lockText
		entry.doubleXP <- mode.doubleXP
		entry.isNew <- false
		entry.searching <- mode.searching
		entry.tickets <- (mode.name == "coliseum" && hasPersistence) ? Player_GetColiseumTicketCount( player ) : -1
		modeList.append( entry )
	}

	table text = {}
	text.all <- Localize( "#NS_FG_ALL" )
	text.solo <- Localize( "#NS_FG_SOLO" )
	text.mixable <- Localize( "#NS_FG_MIXABLE" )
	text.queue <- Localize( "#NS_FG_QUEUE" )
	text.empty <- Localize( "#NS_FG_EMPTY" )
	text.selectAll <- Localize( "#NS_FG_SELECT_ALL" )
	text.clear <- Localize( "#NS_FG_CLEAR" )
	text.start <- Localize( "#NS_FG_START" )
	text.create <- Localize( "#NS_FG_CREATE" )
	text.invite <- Localize( "#NS_FG_INVITE" )
	text.pickOne <- Localize( "#NS_FG_PICK_ONE" )
	text.mix <- Localize( "#NS_FG_MIX", "%s1" )
	text.isNew <- Localize( "#NEW" )
	text.doubleXP <- Localize( "#NS_FG_DOUBLE_XP" )
	text.tickets <- Localize( "#NS_FG_TICKETS", "%s1" )
	text.searching <- Localize( "#NS_SEARCHING", "%s1" )
	text.total <- Localize( "#NS_QUEUE_ENTRIES", "%s1" )
	text.hintPick <- Localize( "#NS_FG_HINT_PICK" )
	text.hintTabs <- Localize( "#NS_FG_HINT_TABS" )
	text.back <- Localize( "#BACK" )

	array cats = []
	foreach ( string id in [ "pvp", "coop", "community", "private" ] )
	{
		table cat = {}
		cat.id <- id
		cat.name <- Localize( "#NS_FG_CAT_" + id.toupper() )
		cats.append( cat )
	}

	// The card that holds the official modes that can be searched together, like the original Multiplayer button.
	table mix = {}
	mix.title <- Localize( "#MATCHMAKING_MIXTAPE_PLAY_BUTTON" )
	mix.desc <- Localize( "#MATCHMAKING_MIXTAPE_WARN_BODY_TOP_00" )
	mix.art <- file.mixArt

	table state = {}
	state.mix <- mix
	state.title <- Localize( IsSendOpenInviteTrue() ? "#MENU_HEADER_INVITE_ROOM" : "#MENU_HEADER_FIND_GAME" )
	state.invite <- IsSendOpenInviteTrue()
	state.pad <- IsControllerModeActive()
	state.first <- first
	state.total <- (hasSearchCounts && !missingSearchCounts) ? total : -1
	state.modes <- modeList
	state.cats <- cats
	state.text <- text
	return EncodeJSON( state )
}

void function PushState()
{
	if ( !file.ready || !GetUIPlayer() )
		return
	string state = BuildState()
	if ( state == file.lastState )
		return
	file.lastState = state
	NSUiSendToPage( "state", state )
}

void function SetPageVisible( bool visible, bool force = false )
{
	if ( !force && file.visible == visible )
		return
	file.visible = visible
	if ( NSUiIsPageOpen() )
	{
		NSUiSendToPage( "show", visible ? "{\"show\":true}" : "{\"show\":false}" )
		NSUiSetPageInput( visible ? PAGE_INPUT_MOUSE : PAGE_INPUT_NONE )
	}
}

void function OnFindGame_Open()
{
	StopMatchmaking()
	UI_SetPresentationType( ePresentationType.NO_MODELS )
	if ( file.threadRunning )
	{
		if ( NSUiIsPageOpen() )
		{
			file.lastState = ""
			if ( file.ready )
			{
				SetPageVisible( true, true )
				PushState()
			}
		}
		return
	}
	thread FindGamePage_Thread()
}

void function OnFindGame_Close()
{
	SetPageVisible( false, true )
	Signal( uiGlobal.signalDummy, "StopFindGamePage" )
	NSUiClosePage()
}

void function FindGamePage_Thread()
{
	Signal( uiGlobal.signalDummy, "StopFindGamePage" )
	EndSignal( uiGlobal.signalDummy, "StopFindGamePage" )
	EndSignal( uiGlobal.signalDummy, "CleanupInGameMenus" )

	file.threadRunning = true
	file.ready = false
	file.visible = false
	file.transitionQueued = false
	file.lastState = ""
	file.artCache.clear()
	file.iconCache.clear()
	file.sceneCache.clear()
	file.mixArt = NSUiGetGameImage( $"rui/menu/gametype_select/mixtape_play_image" )

	OnThreadEnd(
		function() : ()
		{
			file.threadRunning = false
			file.ready = false
			file.visible = false
			file.transitionQueued = false
			NSUiClosePage()
		}
	)

	if ( !NSUiOpenPage( FIND_GAME_PAGE, PAGE_INPUT_NONE ) )
	{
		thread UseOriginalMenu( true )
		return
	}

	bool needsReopen = false
	float nextState = 0.0
	while ( IsMenuInMenuStack( file.menu ) )
	{
		if ( !NSUiIsPageOpen() )
		{
			if ( uiGlobal.activeMenu != file.menu )
			{
				// Dialog or submenu is on top; keep waiting and reopen once Find Game returns to the front.
				needsReopen = true
				file.ready = false
				file.visible = false
				file.lastState = ""
				WaitFrame()
				continue
			}

			if ( needsReopen )
			{
				needsReopen = false
				file.ready = false
				file.visible = false
				file.lastState = ""
				if ( !NSUiOpenPage( FIND_GAME_PAGE, PAGE_INPUT_NONE ) )
				{
					thread UseOriginalMenu( true )
					return
				}
				nextState = 0.0
				WaitFrame()
				continue
			}

			// Failed to load before ready -> mark pageFailed; transient external close -> fall back without poisoning pageFailed.
			thread UseOriginalMenu( !file.ready )
			return
		}

		for ( ;; )
		{
			array<string> action = NSUiPollPageAction()
			if ( action.len() < 2 )
				break
			RunPageAction( action[0], action[1] )
			if ( !IsMenuInMenuStack( file.menu ) )
				return
			if ( file.transitionQueued )
				break
			nextState = 0.0
		}

		if ( file.ready && !file.transitionQueued )
		{
			// Dialogs and other menus are drawn by the game, below the page.
			SetPageVisible( uiGlobal.activeMenu == file.menu )
			if ( file.visible && Time() >= nextState )
			{
				PushState() // party size, catalog, tickets, controller
				nextState = Time() + 0.5
			}
		}
		WaitFrame()
	}
}

void function UseOriginalMenu( bool markFailed )
{
	WaitEndFrame()
	printt( "Find Game page unavailable, using the original menu" )
	if ( markFailed )
		file.pageFailed = true
	if ( uiGlobal.activeMenu == file.menu )
	{
		string fallbackMenu = MixtapeMatchmakingIsEnabled() ? "PlaylistMixtapeMenu" : "PlaylistMenu"
		AdvanceMenu( GetMenu( fallbackMenu ), true )
	}
}

void function RunPageAction( string action, string value )
{
	if ( action == "ready" )
	{
		file.ready = true
		return
	}
	if ( uiGlobal.activeMenu != file.menu )
		return

	switch ( action )
	{
		case "back":
			if ( !file.transitionQueued )
			{
				file.transitionQueued = true
				thread CloseFromPage_Thread()
			}
			break
		case "toggle":
			ToggleMode( value )
			break
		case "all":
			SetAllModes( value == "1" )
			break
		case "start":
			if ( !file.transitionQueued )
			{
				file.transitionQueued = true
				thread StartMix_Thread()
			}
			break
		case "solo":
			if ( !file.transitionQueued )
			{
				file.transitionQueued = true
				thread StartSolo_Thread( value )
			}
			break
		case "sound":
			if ( value == "focus" )
				EmitUISound( "menu_focus" )
			else if ( value == "denied" )
				EmitUISound( "blackmarket_purchase_fail" )
			else
				EmitUISound( "menu_accept" )
			break
	}
}

// Run menu-closing actions on a detached thread after WaitEndFrame() so OnFindGame_Close()
// signaling StopFindGamePage cannot kill the calling thread midway through CloseActiveMenu().
void function CloseFromPage_Thread()
{
	WaitEndFrame()
	file.transitionQueued = false
	if ( uiGlobal.activeMenu != file.menu )
		return
	CloseActiveMenu( true )
	if ( uiGlobal.activeMenu == file.menu && file.ready && NSUiIsPageOpen() )
		SetPageVisible( true, true )
}

void function StartMix_Thread()
{
	WaitEndFrame()
	file.transitionQueued = false
	if ( uiGlobal.activeMenu != file.menu )
		return
	StartMix()
}

void function StartSolo_Thread( string name )
{
	WaitEndFrame()
	file.transitionQueued = false
	if ( uiGlobal.activeMenu != file.menu )
		return
	StartSolo( name )
}

bool function IsValidPlaylistTokenString( string s )
{
	if ( s == "" )
		return false
	string allowed = "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_,-"
	for ( int i = 0; i < s.len(); i++ )
	{
		if ( allowed.find( s.slice( i, i + 1 ) ) == null )
			return false
	}
	return true
}

void function StartMix()
{
	if ( AmIPartyMember() || !IsPartyLeader() || InPendingOpenInvite() || NSMatchmakingHasForfeitedMatch() )
	{
		EmitUISound( "blackmarket_purchase_fail" )
		return
	}

	array<string> unchecked = GetUnchecked()
	array<string> names
	foreach ( FGMode mode in GetModes() )
	{
		if ( !mode.solo && !unchecked.contains( mode.name ) && GetLockText( mode ) == "" )
			names.append( mode.name )
	}
	if ( names.len() == 0 )
		return

	string playlists = ConvertStringArrayToCSS( names )
	EmitUISound( "menu_accept" )
	CloseActiveMenu()
	printt( "Setting match_playlist to '" + playlists + "' from Find Game" )
	SetNextAutoMatchmakingPlaylist( playlists )
	if ( IsSendOpenInviteTrue() )
	{
		if ( IsValidPlaylistTokenString( playlists ) )
			ClientCommand( "openinvite playlist " + playlists )
	}
	else
		StartMatchmakingPlaylists( playlists )
}

void function StartSolo( string name )
{
	if ( AmIPartyMember() || !IsPartyLeader() || InPendingOpenInvite() || NSMatchmakingHasForfeitedMatch() )
	{
		EmitUISound( "blackmarket_purchase_fail" )
		return
	}

	foreach ( FGMode mode in GetModes() )
	{
		if ( mode.name != name || !mode.solo )
			continue

		if ( GetLockText( mode ) != "" )
		{
			EmitUISound( "blackmarket_purchase_fail" )
			return
		}

		if ( name == "private_match" && !IsSendOpenInviteTrue() )
		{
			// Like the lobby button. The original handler first waits for a party that never forms here.
			EmitUISound( "menu_accept" )
			CloseActiveMenu()
			ClientCommand( "StartPrivateMatchSearch" )
			return
		}

		// The original click handler does the rest: Frontier Defense, Coliseum tickets, unlocks.
		array<var> refreshButtons
		Hud_SetLocked( file.lockProxy, false )
		EmitUISound( "menu_accept" )
		SetNextAutoMatchmakingPlaylist( "" )
		if ( PlaylistButton_Click_Internal( file.lockProxy, name, refreshButtons ) )
			SetNextAutoMatchmakingPlaylist( name )
		return
	}
}

////////////////////////////////
// Controller and keyboard. Registered once; SendKey ignores them unless the page is in front.

void function RegisterPageKeys()
{
	RegisterButtonPressedCallback( BUTTON_DPAD_LEFT, OnKey_Left )
	RegisterButtonPressedCallback( BUTTON_DPAD_RIGHT, OnKey_Right )
	RegisterButtonPressedCallback( BUTTON_DPAD_UP, OnKey_Up )
	RegisterButtonPressedCallback( BUTTON_DPAD_DOWN, OnKey_Down )
	RegisterButtonPressedCallback( STICK1_LEFT, OnKey_Left )
	RegisterButtonPressedCallback( STICK1_RIGHT, OnKey_Right )
	RegisterButtonPressedCallback( STICK1_UP, OnKey_Up )
	RegisterButtonPressedCallback( STICK1_DOWN, OnKey_Down )
	RegisterButtonPressedCallback( BUTTON_A, OnKey_Accept )
	RegisterButtonPressedCallback( BUTTON_X, OnKey_Start )
	RegisterButtonPressedCallback( BUTTON_Y, OnKey_All )
	RegisterButtonPressedCallback( BUTTON_SHOULDER_LEFT, OnKey_Prev )
	RegisterButtonPressedCallback( BUTTON_SHOULDER_RIGHT, OnKey_Next )
	RegisterButtonPressedCallback( KEY_LEFT, OnKey_Left )
	RegisterButtonPressedCallback( KEY_RIGHT, OnKey_Right )
	RegisterButtonPressedCallback( KEY_UP, OnKey_Up )
	RegisterButtonPressedCallback( KEY_DOWN, OnKey_Down )
	RegisterButtonPressedCallback( KEY_ENTER, OnKey_Accept )
}

void function SendKey( string key )
{
	if ( file.visible && uiGlobal.activeMenu == file.menu )
		NSUiSendToPage( "key", "{\"key\":\"" + key + "\"}" )
}

void function OnKey_Left( var button ) { SendKey( "left" ) }
void function OnKey_Right( var button ) { SendKey( "right" ) }
void function OnKey_Up( var button ) { SendKey( "up" ) }
void function OnKey_Down( var button ) { SendKey( "down" ) }
void function OnKey_Accept( var button ) { SendKey( "accept" ) }
void function OnKey_Start( var button ) { SendKey( "start" ) }
void function OnKey_All( var button ) { SendKey( "all" ) }
void function OnKey_Prev( var button ) { SendKey( "prev" ) }
void function OnKey_Next( var button ) { SendKey( "next" ) }
