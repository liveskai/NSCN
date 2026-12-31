global function GetPlaylistMenuName
global function InitPlaylistMixtapeMenu
global function InitPlaylistMixtapeChecklistMenu
global function MixtapeMatchmakingIsEnabled
global function GetChecklistPlaylistsArray
global function GetMixtapeMatchmakingVersion
global function IsMixtapeVersionNew
global function PrintPlaylistAvailability
global function ConvertStringArrayToCSS

//script_ui AdvanceMenu( GetMenu( "PlaylistMixtapeMenu" ) )

struct
{
	var mixtapeMenu

	array<var> promoButtons
	array<var> checklistIconButtons
	var playButton
	var pveButton
	var pickButton

	var menuTitle
	var contentDescriptionTitle
	var contentDescription
	var notifyNewTitle

	bool isOnPlaylistCheckboxButton
	bool isOnPromoButton
	bool isOnPlayButton
	bool isShowingPlayButtonDescription

	string lastFocusedPlaylistDisplayName
	string lastFocusedPlaylistNoteText

	/////

	var checklistMenu
	array<var> checklistButtons
	int checklistButtonsFirstVisibleIndex
	array<string> activeChecksOnOpen

	var focusDescription
	int topBGHeight
	int lastServerPlaylistsRevision = -1
} file

struct promoInfo
{
	string playlistName
	bool isPromoLocked
	bool isDoubleXP
	string titleOverride
	string descOverride
	string promoNoteOverride
	string imageOverride
	int searchingCount = -1
}
struct checkInfo
{
	string playlistName
	bool isChecked
	bool isServerLocked
	string titleOverride
	string descOverride
	string promoNoteOverride
	string imageOverride
	int searchingCount = -1
}
struct
{
	array<promoInfo> promo
	array<checkInfo> checks
} pplInfo

const int MM_PLACEMENT_CHECKLIST = 0
const int MM_PLACEMENT_PROMO = 1
const int MM_PLACEMENT_PVE = 2

asset function SafeGetPlaylistImage( string playlistName, string imageOverride = "" )
{
	string imageName = imageOverride.len() > 0 ? imageOverride : GetPlaylistVarOrUseValue( playlistName, "image", "default" )
	var dataTable = GetDataTable( $"datatable/playlist_items.rpak" )
	int colPlaylist = GetDataTableColumnByName( dataTable, "playlist" )
	int row = GetDataTableRowMatchingStringValue( dataTable, colPlaylist, imageName )
	if ( row == -1 )
		row = GetDataTableRowMatchingStringValue( dataTable, colPlaylist, "default" )
	if ( row == -1 )
		row = 0
	return GetDataTableAsset( dataTable, row, GetDataTableColumnByName( dataTable, "image" ) )
}

asset function SafeGetPlaylistThumbnailImage( string playlistName, string imageOverride = "" )
{
	string imageName = imageOverride.len() > 0 ? imageOverride : GetPlaylistVarOrUseValue( playlistName, "image", playlistName )
	var dataTable = GetDataTable( $"datatable/playlist_items.rpak" )
	int colPlaylist = GetDataTableColumnByName( dataTable, "playlist" )
	int row = GetDataTableRowMatchingStringValue( dataTable, colPlaylist, imageName )
	if ( row == -1 )
		row = GetDataTableRowMatchingStringValue( dataTable, colPlaylist, "default" )
	if ( row == -1 )
		row = 0
	return GetDataTableAsset( dataTable, row, GetDataTableColumnByName( dataTable, "thumbnail" ) )
}

string function ResolvePlaylistTitle( string playlistName, string titleOverride )
{
	if ( titleOverride.len() > 0 )
		return titleOverride
	return GetPlaylistVarOrUseValue( playlistName, "name", playlistName )
}

string function ResolvePlaylistDescription( string playlistName, string descOverride, int searchingCount = -1 )
{
	string desc = descOverride.len() > 0 ? descOverride : GetPlaylistVarOrUseValue( playlistName, "description", "#UNKNOWN_PLAYLIST_NAME" )
	if ( searchingCount >= 0 )
		return Localize( desc ) + "\n\n" + Localize( "#NS_SEARCHING", string( searchingCount ) )
	return desc
}

string function ResolvePlaylistPromoNote( string playlistName, string noteOverride )
{
	if ( noteOverride.len() > 0 )
		return noteOverride
	return GetPlaylistVarOrUseValue( playlistName, "promo_note", "" )
}

int function FindFirstFreeCheckSlot()
{
	for ( int i = 0; i < CHECKLIST_SLOT_COUNT; ++i )
	{
		if ( pplInfo.checks[i].playlistName.len() == 0 )
			return i
	}
	return -1
}

int function FindFirstFreePromoSlot( bool allowPveSlot )
{
	int limit = allowPveSlot ? PROMO_SLOT_COUNT : (PROMO_SLOT_COUNT - 1)
	for ( int i = 0; i < limit; ++i )
	{
		if ( pplInfo.promo[i].playlistName.len() == 0 )
			return i
	}
	return -1
}


bool function MixtapeMatchmakingIsEnabled()
{
	bool result = (Code_GetCurrentPlaylistVarOrUseValue( "mixtape_matchmaking", "0" ) == "1")
	return result
}

string function GetPlaylistMenuName()
{
	bool mixtapeMatchmakingEnabled = MixtapeMatchmakingIsEnabled()
	if ( mixtapeMatchmakingEnabled )
		return NSFindGame_IsAvailable() ? "NSFindGameMenu" : MIXTAPE_MENU_NAME

	return "PlaylistMenu"
}

const int PROMO_SLOT_COUNT = 10
const int CHECKLIST_SLOT_COUNT = 15

void function ParsePlaylistInfos()
{
	pplInfo.promo.clear()
	pplInfo.promo.resize( PROMO_SLOT_COUNT )
	pplInfo.checks.clear()
	pplInfo.checks.resize( CHECKLIST_SLOT_COUNT )

	array<string> checkDisables = GetCheckDisablesFromConvar()
	file.lastServerPlaylistsRevision = NSGetServerMatchmakingPlaylistsRevision()

	if ( NSHasServerMatchmakingPlaylists() )
	{
		int count = NSGetServerMatchmakingPlaylistCount()
		bool hasPrivateMatch = false

		for ( int i = 0; i < count; ++i )
		{
			string playlistName = NSGetServerMatchmakingPlaylistName( i )
			if ( playlistName.len() == 0 )
				continue

			if ( playlistName == "private_match" )
				hasPrivateMatch = true

			int placement = NSGetServerMatchmakingPlaylistPlacement( i )
			int preferredSlot = NSGetServerMatchmakingPlaylistSlot( i )
			bool isDoubleXP = NSGetServerMatchmakingPlaylistDoubleXP( i )
			bool isLocked = NSGetServerMatchmakingPlaylistLocked( i )
			string promoNote = NSGetServerMatchmakingPlaylistPromoNote( i )
			string titleOverride = NSGetServerMatchmakingPlaylistTitle( i )
			string descOverride = NSGetServerMatchmakingPlaylistDescription( i )
			string imageOverride = NSGetServerMatchmakingPlaylistImage( i )
			int searchingCount = NSGetServerMatchmakingPlaylistSearchingCount( i )

			if ( placement == MM_PLACEMENT_CHECKLIST )
			{
				int slot = -1
				if ( preferredSlot >= 0 && preferredSlot < CHECKLIST_SLOT_COUNT && pplInfo.checks[preferredSlot].playlistName.len() == 0 )
					slot = preferredSlot
				else
					slot = FindFirstFreeCheckSlot()

				if ( slot >= 0 )
				{
					pplInfo.checks[slot].playlistName = playlistName
					pplInfo.checks[slot].isChecked = !(checkDisables.contains( playlistName ))
					pplInfo.checks[slot].isServerLocked = isLocked
					pplInfo.checks[slot].titleOverride = titleOverride
					pplInfo.checks[slot].descOverride = descOverride
					pplInfo.checks[slot].promoNoteOverride = promoNote
					pplInfo.checks[slot].imageOverride = imageOverride
					pplInfo.checks[slot].searchingCount = searchingCount
				}
			}
			else if ( placement == MM_PLACEMENT_PVE )
			{
				int slot = -1
				if ( preferredSlot >= 0 && preferredSlot < PROMO_SLOT_COUNT && pplInfo.promo[preferredSlot].playlistName.len() == 0 )
					slot = preferredSlot
				else if ( pplInfo.promo[PROMO_SLOT_COUNT - 1].playlistName.len() == 0 )
					slot = PROMO_SLOT_COUNT - 1 // PromoButton09 big PvE card
				else
					slot = FindFirstFreePromoSlot( false )

				if ( slot >= 0 )
				{
					pplInfo.promo[slot].playlistName = playlistName
					pplInfo.promo[slot].isPromoLocked = isLocked
					pplInfo.promo[slot].isDoubleXP = isDoubleXP
					pplInfo.promo[slot].titleOverride = titleOverride
					pplInfo.promo[slot].descOverride = descOverride
					pplInfo.promo[slot].promoNoteOverride = promoNote
					pplInfo.promo[slot].imageOverride = imageOverride
					pplInfo.promo[slot].searchingCount = searchingCount
				}
			}
			else // MM_PLACEMENT_PROMO
			{
				int slot = -1
				if ( preferredSlot >= 0 && preferredSlot < (PROMO_SLOT_COUNT - 1) && pplInfo.promo[preferredSlot].playlistName.len() == 0 )
					slot = preferredSlot
				else
					slot = FindFirstFreePromoSlot( false )

				if ( slot >= 0 )
				{
					pplInfo.promo[slot].playlistName = playlistName
					pplInfo.promo[slot].isPromoLocked = isLocked
					pplInfo.promo[slot].isDoubleXP = isDoubleXP
					pplInfo.promo[slot].titleOverride = titleOverride
					pplInfo.promo[slot].descOverride = descOverride
					pplInfo.promo[slot].promoNoteOverride = promoNote
					pplInfo.promo[slot].imageOverride = imageOverride
					pplInfo.promo[slot].searchingCount = searchingCount
				}
			}
		}

		// Always keep local Private Match accessible on a promo slot so custom lobbies stay reachable.
		if ( !hasPrivateMatch )
		{
			int pmSlot = int( GetPlaylistVarOrUseValue( "private_match", "mixtape_promo_slot", "1" ) )
			if ( pmSlot < 0 || pmSlot >= (PROMO_SLOT_COUNT - 1) || pplInfo.promo[pmSlot].playlistName.len() > 0 )
				pmSlot = FindFirstFreePromoSlot( false )

			if ( pmSlot >= 0 )
			{
				pplInfo.promo[pmSlot].playlistName = "private_match"
				pplInfo.promo[pmSlot].isPromoLocked = (GetPlaylistVarOrUseValue( "private_match", "mixtape_promo_islocked", "0" ) == "1")
				pplInfo.promo[pmSlot].isDoubleXP = false
			}
		}

		return
	}

	int plCount = GetPlaylistCount()
	for ( int idx = 0; idx < plCount; ++idx )
	{
		string playlistName = string( GetPlaylistName( idx ) )

		bool visible = GetPlaylistVarOrUseValue( playlistName, "visible", "0" ) == "1"
		if ( !visible )
			continue

		int promoSlot = int( GetPlaylistVarOrUseValue( playlistName, "mixtape_promo_slot", "-1" ) )
		if ( (promoSlot >= 0) && (promoSlot < PROMO_SLOT_COUNT) )
		{
			pplInfo.promo[promoSlot].playlistName = playlistName
			pplInfo.promo[promoSlot].isPromoLocked = (GetPlaylistVarOrUseValue( playlistName, "mixtape_promo_islocked", "0" ) == "1")
			pplInfo.promo[promoSlot].isDoubleXP = (GetPlaylistVarOrUseValue( playlistName, "double_xp_enabled", "0" ) == "1")
		}

		int mixtapeSlot = int( GetPlaylistVarOrUseValue( playlistName, "mixtape_slot", "-1" ) )
		if ( (mixtapeSlot >= 0) && (mixtapeSlot < CHECKLIST_SLOT_COUNT) )
		{
			pplInfo.checks[mixtapeSlot].playlistName = playlistName
			pplInfo.checks[mixtapeSlot].isChecked = !(checkDisables.contains( playlistName ))
		}
	}
}

array<string> function GetChecklistPlaylistsArray()
{
	array<string> results
	results.resize( CHECKLIST_SLOT_COUNT )

	if ( NSHasServerMatchmakingPlaylists() )
	{
		int count = NSGetServerMatchmakingPlaylistCount()
		for ( int i = 0; i < count; ++i )
		{
			if ( NSGetServerMatchmakingPlaylistPlacement( i ) != MM_PLACEMENT_CHECKLIST )
				continue

			string playlistName = NSGetServerMatchmakingPlaylistName( i )
			if ( playlistName.len() == 0 )
				continue

			int preferredSlot = NSGetServerMatchmakingPlaylistSlot( i )
			int slot = -1
			if ( preferredSlot >= 0 && preferredSlot < CHECKLIST_SLOT_COUNT && results[preferredSlot].len() == 0 )
			{
				slot = preferredSlot
			}
			else
			{
				for ( int s = 0; s < CHECKLIST_SLOT_COUNT; ++s )
				{
					if ( results[s].len() == 0 )
					{
						slot = s
						break
					}
				}
			}

			if ( slot >= 0 )
				results[slot] = playlistName
		}
		return results
	}

	int plCount = GetPlaylistCount()
	for ( int idx = 0; idx < plCount; ++idx )
	{
		string playlistName = string( GetPlaylistName( idx ) )

		bool visible = GetPlaylistVarOrUseValue( playlistName, "visible", "0" ) == "1"
		if ( !visible )
			continue

		int mixtapeSlot = int( GetPlaylistVarOrUseValue( playlistName, "mixtape_slot", "-1" ) )
		if ( (mixtapeSlot >= 0) && (mixtapeSlot < CHECKLIST_SLOT_COUNT) )
			results[mixtapeSlot] = playlistName
	}

	return results
}

const string MIXTAPE_MENU_NAME = "PlaylistMixtapeMenu"
void function InitPlaylistMixtapeMenu()
{
	RegisterSignal( "StopUpdateChecklistIconButtons" )
	RegisterSignal( "StopUpdatePromoButtons" )

	file.mixtapeMenu = GetMenu( MIXTAPE_MENU_NAME )

	file.menuTitle = Hud_GetChild( file.mixtapeMenu, "MenuTitle" )

	// Promo Buttons

	for ( int idx = 0; idx < PROMO_SLOT_COUNT; ++idx )
	{
		string btnName = ("PromoButton" + format( "%02d", idx ))
		var button = Hud_GetChild( file.mixtapeMenu, btnName )

		file.promoButtons.append( button )

		AddButtonEventHandler( button, UIE_CLICK, OnPromoButtonClick )
		AddButtonEventHandler( button, UIE_GET_FOCUS, OnPromoButtonFocus )
		AddButtonEventHandler( button, UIE_LOSE_FOCUS, OnPromoButtonFocusLost )
	}

	for ( int idx = 0; idx < CHECKLIST_SLOT_COUNT; ++idx )
	{
		string buttonName = ("BtnPlaylistIcon" + format( "%02d", idx ))
		var button = Hud_GetChild( file.mixtapeMenu, buttonName )

		AddButtonEventHandler( button, UIE_CLICK, OnChecklistIconButtonClick )
		AddButtonEventHandler( button, UIE_GET_FOCUS, OnChecklistIconButtonFocus )
		AddButtonEventHandler( button, UIE_LOSE_FOCUS, OnChecklistIconButtonFocusLost )
		file.checklistIconButtons.append( button )
	}

	file.playButton = Hud_GetChild( file.mixtapeMenu, "PlayButton" )
	AddButtonEventHandler( file.playButton, UIE_CLICK, OnPlayButtonClick )
	AddButtonEventHandler( file.playButton, UIE_GET_FOCUS, OnPlayButtonFocus )
	AddButtonEventHandler( file.playButton, UIE_LOSE_FOCUS, OnPlayButtonFocusLost )

	file.pveButton = Hud_GetChild( file.mixtapeMenu, "PromoButton09" )

	file.pickButton = Hud_GetChild( file.mixtapeMenu, "PickButton" )
	AddButtonEventHandler( file.pickButton, UIE_CLICK, OnPickButtonClick )
	AddButtonEventHandler( file.pickButton, UIE_GET_FOCUS, OnPickButtonFocus )

	file.contentDescriptionTitle = Hud_GetChild( file.mixtapeMenu, "ContentDescriptionTitle" )
	file.contentDescription = Hud_GetChild( file.mixtapeMenu, "ContentDescription" )
	Hud_SetText( file.contentDescription, "" )
	file.notifyNewTitle = Hud_GetChild( file.mixtapeMenu, "NotifyNewTitle" )
	Hud_SetText( file.notifyNewTitle, "#NEW" )
	Hud_SetVisible( file.notifyNewTitle, false )

	AddMenuEventHandler( file.mixtapeMenu, eUIEvent.MENU_OPEN, OnOpenPlaylistMixtapeMenu )

	//AddMenuFooterOption( file.mixtapeMenu, BUTTON_A, "#A_BUTTON_SELECT" )
	AddMenuFooterOption( file.mixtapeMenu, BUTTON_B, "#B_BUTTON_BACK", "#BACK" )
	AddMenuFooterOption( file.mixtapeMenu, BUTTON_Y, "#Y_BUTTON_TOGGLE_ALL", "#TOGGLE_ALL", ToggleAllCheckboxButtons, null )
	//AddMenuFooterOption( file.mixtapeMenu, BUTTON_X, "#X_BUTTON_DETAILS", "#MOUSE2_DETAILS", null, IsOnADetailsButton )

	file.focusDescription = Hud_GetChild( file.mixtapeMenu, "FocusDescription" )
	file.topBGHeight = Hud_GetHeight( Hud_GetChild( file.mixtapeMenu, "BackgroundLeft" ) )
}

bool function IsOnADetailsButton()
{
	if ( file.isOnPlaylistCheckboxButton )
		return true
	if ( file.isOnPromoButton )
		return true
	if ( file.isOnPlayButton )
		return true

	return false
}

/////////////////
void function UpdateChecklistIconButtonsThread()
{
	Signal( uiGlobal.signalDummy, "StopUpdateChecklistIconButtons" )
	EndSignal( uiGlobal.signalDummy, "StopUpdateChecklistIconButtons" )

	while ( GetTopNonDialogMenu() == GetMenu( MIXTAPE_MENU_NAME ) )
	{
		if ( NSGetServerMatchmakingPlaylistsRevision() != file.lastServerPlaylistsRevision )
		{
			RefreshMixtapeMenuFromPlaylists()
		}

		if ( GetUIPlayer() )
		{
			int enableCount = 0

			string singlePlaylistName
			int length = file.checklistIconButtons.len()
			for( int idx = 0; idx < length; ++idx )
			{
				var panel = file.checklistIconButtons[idx]
				var panelRui = Hud_GetRui( panel )
				string playlistName = pplInfo.checks[idx].playlistName
				if ( playlistName.len() == 0 )
					continue

				bool isLocked = pplInfo.checks[idx].isServerLocked || PlaylistShouldShowAsLocked( playlistName )
				RuiSetBool( panelRui, "isLocked", isLocked )

				bool isChecked = pplInfo.checks[idx].isChecked
				RuiSetBool( panelRui, "isChecked", isChecked )

				if ( isChecked && !isLocked )
				{
					++enableCount
					if ( enableCount == 1 )
						singlePlaylistName = ResolvePlaylistTitle( playlistName, pplInfo.checks[idx].titleOverride )
				}

				bool isMuted = (file.isOnPromoButton)
				RuiSetBool( panelRui, "isMuted", isMuted )

				bool isGlowing = (file.isOnPlayButton)
				RuiSetBool( panelRui, "isGlowing", isGlowing )
			}

			//
			{
				var playRui = Hud_GetRui( file.playButton )
				RuiSetInt( playRui, "enabledPlaylistCount", enableCount )
				RuiSetString( playRui, "playlistNoteName", singlePlaylistName )
			}
		}
		WaitFrame()
	}
}

void function ApplyChecklistIconButtonsVisuals()
{
	int length = file.checklistIconButtons.len()
	for( int idx = 0; idx < length; ++idx )
	{
		var button = file.checklistIconButtons[idx]
		string playlistName = pplInfo.checks[idx].playlistName

		Hud_SetVisible( button, false )

		if ( playlistName.len() == 0 )
			continue

		var buttonRui = Hud_GetRui( button )
		asset playlistThumbnail = SafeGetPlaylistThumbnailImage( playlistName, pplInfo.checks[idx].imageOverride )
		RuiSetImage( buttonRui, "checkImage", playlistThumbnail )

		string abbr = GetPlaylistVarOrUseValue( playlistName, "abbreviation", playlistName )
		RuiSetString( buttonRui, "abbreviation", Localize( abbr ) )
	}
}

void function SetupChecklistIconButtons()
{
	ApplyChecklistIconButtonsVisuals()
	thread UpdateChecklistIconButtonsThread()
}

void function RefreshDescriptionTitle( bool asEnabled )
{
	if ( file.isOnPlaylistCheckboxButton && (file.lastFocusedPlaylistDisplayName.len() > 0) )
	{
		string titleText = Localize( file.lastFocusedPlaylistDisplayName )
		Hud_SetText( file.contentDescriptionTitle, titleText )

		string noteText = Localize( file.lastFocusedPlaylistNoteText )
		Hud_SetText( file.contentDescription, noteText )

		if ( asEnabled )
			Hud_SetColor( file.contentDescriptionTitle, 255, 184, 0, 255 )
		else
			Hud_SetColor( file.contentDescriptionTitle, 128, 128, 128, 255 )
	}
	else
	{
		Hud_SetText( file.contentDescriptionTitle, "#MATCHMAKING_MIXTAPE_CHOOSE_INFO" )
		Hud_SetText( file.contentDescription, "" )

		Hud_SetColor( file.contentDescriptionTitle, 192, 192, 192, 192 )
	}
}

void function SetDescriptionTitleForIconButton( int buttonID )
{
	string playlistName = pplInfo.checks[buttonID].playlistName
	file.lastFocusedPlaylistDisplayName = ResolvePlaylistTitle( playlistName, pplInfo.checks[buttonID].titleOverride )
	file.lastFocusedPlaylistNoteText = ResolvePlaylistPromoNote( playlistName, pplInfo.checks[buttonID].promoNoteOverride )

	bool isChecked = pplInfo.checks[buttonID].isChecked
	RefreshDescriptionTitle( isChecked )
}

void function OnChecklistIconButtonFocus( var button )
{
	file.isOnPlaylistCheckboxButton = true
	file.isOnPromoButton = false
	file.isOnPlayButton = false

	int buttonID = int( Hud_GetScriptID( button ) )
	SetDescriptionTitleForIconButton( buttonID )

	string descText = ResolvePlaylistDescription(
		pplInfo.checks[buttonID].playlistName,
		pplInfo.checks[buttonID].descOverride,
		pplInfo.checks[buttonID].searchingCount )
	Hud_SetText( file.focusDescription, descText )
	file.isShowingPlayButtonDescription = false

	//SetMixtapeVersionCurrent()
}

void function OnChecklistIconButtonFocusLost( var button )
{
//	file.isOnPlaylistCheckboxButton = false
	file.lastFocusedPlaylistDisplayName = ""
	file.lastFocusedPlaylistNoteText = ""
	RefreshDescriptionTitle( false )
}

void function OnChecklistIconButtonClick( var button )
{
	int buttonID = int( Hud_GetScriptID( button ) )

	if ( pplInfo.checks[buttonID].isServerLocked || PlaylistShouldShowAsLocked( pplInfo.checks[buttonID].playlistName ) )
		return

	bool wasChecked = pplInfo.checks[buttonID].isChecked
	pplInfo.checks[buttonID].isChecked = !(wasChecked)
	WriteCheckDisablesToConvar()

	BouncePlayNoteText( !wasChecked )

	SetDescriptionTitleForIconButton( buttonID )

	SetMixtapeVersionCurrent()
}

bool function AreAnyPlaylistsCheckedOff()
{
	int count = pplInfo.checks.len()
	for ( int idx = 0; idx < count; ++idx )
	{
		string playlistName = pplInfo.checks[idx].playlistName
		if ( playlistName.len() <= 0 )
			continue

		if ( !pplInfo.checks[idx].isChecked )
			return true
	}

	return false
}

void function ToggleAllCheckboxButtons( var button )
{
	bool turnAllOn = AreAnyPlaylistsCheckedOff()

	int count = pplInfo.checks.len()
	for ( int idx = 0; idx < count; ++idx )
	{
		string playlistName = pplInfo.checks[idx].playlistName
		if ( playlistName.len() <= 0 )
			continue

		bool wasChecked = pplInfo.checks[idx].isChecked
		if ( turnAllOn && wasChecked )
			continue
		if ( !turnAllOn && !wasChecked )
			continue

		pplInfo.checks[idx].isChecked = !wasChecked
	}
	WriteCheckDisablesToConvar()

	RefreshDescriptionTitle( turnAllOn )

	BouncePlayNoteText( turnAllOn )

	if ( turnAllOn )
		EmitUISound( "Menu_LoadOut_Weapon_Select" )
	else
		EmitUISound( "Menu_LoadOut_PilotCamo_Select" )

	if ( file.isShowingPlayButtonDescription )
		Hud_SetText( file.focusDescription, GetPlayButtonDescription() )
}

void function SetChecklistIconButtonsVisible( bool setBool )
{
	int length = file.checklistIconButtons.len()
	for( int idx = 0; idx < length; ++idx )
	{
		var button = file.checklistIconButtons[idx]
		string playlistName = pplInfo.checks[idx].playlistName

		if ( playlistName.len() == 0 )
		{
			Hud_SetVisible( button, false )
			continue
		}

		Hud_SetVisible( button, setBool )
	}
}
/////////////////

void function UpdatePromoButtonsThread()
{
	Signal( uiGlobal.signalDummy, "StopUpdatePromoButtons" )
	EndSignal( uiGlobal.signalDummy, "StopUpdatePromoButtons" )

	while ( GetTopNonDialogMenu() == GetMenu( MIXTAPE_MENU_NAME ) )
	{
		if ( GetUIPlayer() )
		{
			int length = file.promoButtons.len()
			for( int idx = 0; idx < length; ++idx )
			{
				var button = file.promoButtons[idx]
				var buttonRui = Hud_GetRui( button )
				string playlistName = pplInfo.promo[idx].playlistName
				if ( playlistName.len() == 0 )
					continue

				UpdatePlaylistButton( button, playlistName, pplInfo.promo[idx].isPromoLocked )
				RuiSetBool( buttonRui, "doubleXP", pplInfo.promo[idx].isDoubleXP )
			}

		}
		WaitFrame()
	}
}

void function ApplyPromoButtonsVisuals()
{
	int numPromoButtons = 0
	int length = file.promoButtons.len()
	for( int idx = 0; idx < length; ++idx )
	{
		var button = file.promoButtons[idx]
		var buttonRui = Hud_GetRui( button )
		string playlistName = pplInfo.promo[idx].playlistName

		if ( playlistName.len() == 0 )
		{
			Hud_SetVisible( button, false )
			continue
		}

		Hud_SetVisible( button, true )
		numPromoButtons++

		if ( idx == (PROMO_SLOT_COUNT - 1) && pplInfo.promo[idx].imageOverride.len() == 0 )
		{
			RuiSetBool( buttonRui, "bigPresentation", true )
			RuiSetImage( buttonRui, "itemImage", $"rui/menu/gametype_select/pve_play_image" )
		}
		else
		{
			asset playlistImage = SafeGetPlaylistImage( playlistName, pplInfo.promo[idx].imageOverride )
			RuiSetImage( buttonRui, "itemImage", playlistImage )
		}

		string displayName = ResolvePlaylistTitle( playlistName, pplInfo.promo[idx].titleOverride )
		RuiSetString( buttonRui, "title", displayName )

		string displayNote = ResolvePlaylistPromoNote( playlistName, pplInfo.promo[idx].promoNoteOverride )
		RuiSetString( buttonRui, "playlistNoteName", displayNote )
		RuiSetBool( buttonRui, "playlistHasPromotText", displayNote != "" )
		RuiSetBool( buttonRui, "doubleXP", pplInfo.promo[idx].isDoubleXP )
	}

	var topBG = Hud_GetChild( file.mixtapeMenu, "BackgroundLeft" )
	var bottomBG = Hud_GetChild( file.mixtapeMenu, "DetailsBackground" )

	Hud_SetHeight( topBG, file.topBGHeight )
	Hud_SetY( bottomBG, Hud_GetBaseY( bottomBG ) )
}

void function SetupPromoButtons()
{
	ApplyPromoButtonsVisuals()
	thread UpdatePromoButtonsThread()
}

// One player can queue for multiple modes. Report entries, not unique players.
void function RefreshSearchCount()
{
	var label = Hud_GetChild( file.mixtapeMenu, "PlayerCount" )
	if ( !NSHasServerMatchmakingPlaylists() )
	{
		Hud_SetText( label, "#PLAYLIST_PLAYERCOUNT_MIXTAPE_SCREEN", GetPlaylistCountDescForRegion( "at" ), GetPlaylistCountDescForWorld( "at" ) )
		return
	}
	int total = 0
	int count = NSGetServerMatchmakingPlaylistCount()
	for ( int i = 0; i < count; i++ )
	{
		int queued = NSGetServerMatchmakingPlaylistSearchingCount( i )
		if ( queued < 0 )
		{
			Hud_SetText( label, "" )
			return
		}
		total += queued
	}
	Hud_SetText( label, Localize( "#NS_QUEUE_ENTRIES", string( total ) ) )
}

void function RefreshMixtapeMenuFromPlaylists()
{
	ParsePlaylistInfos()
	RefreshSearchCount()
	ApplyPromoButtonsVisuals()
	ApplyChecklistIconButtonsVisuals()
	SetChecklistIconButtonsVisible( true )

	if ( GetUIPlayer() )
	{
		for ( int idx = 0; idx < file.promoButtons.len(); ++idx )
		{
			string playlistName = pplInfo.promo[idx].playlistName
			if ( playlistName.len() == 0 )
				continue

			UpdatePlaylistButton( file.promoButtons[idx], playlistName, pplInfo.promo[idx].isPromoLocked )
		}

		for ( int idx = 0; idx < file.checklistIconButtons.len(); ++idx )
		{
			string playlistName = pplInfo.checks[idx].playlistName
			if ( playlistName.len() == 0 )
				continue

			var panelRui = Hud_GetRui( file.checklistIconButtons[idx] )
			bool isLocked = pplInfo.checks[idx].isServerLocked || PlaylistShouldShowAsLocked( playlistName )
			RuiSetBool( panelRui, "isLocked", isLocked )
			RuiSetBool( panelRui, "isChecked", pplInfo.checks[idx].isChecked )
		}
	}

	var focused = GetFocus()
	if ( focused != null && !Hud_IsVisible( focused ) )
		Hud_SetFocused( file.playButton )

	RefreshDescriptionTitle( false )
}

int function GetMixtapeMatchmakingVersion()
{
	int result = int( Code_GetCurrentPlaylistVarOrUseValue( "mixtape_version", "-1" ) )
	return result
}

bool function IsMixtapeVersionNew()
{
	int versionNow = GetMixtapeMatchmakingVersion()
	int lastVersionSeen = GetConVarInt( "match_mixtape_version" )
	bool mixtapeVersionIsNew = (versionNow != lastVersionSeen)
	return mixtapeVersionIsNew
}

void function SetMixtapeVersionCurrent()
{
	int versionNow = GetMixtapeMatchmakingVersion()
	int lastVersionSeen = GetConVarInt( "match_mixtape_version" )
	if ( versionNow == lastVersionSeen )
		return

	SetConVarInt( "match_mixtape_version", versionNow )
	Hud_SetVisible( file.notifyNewTitle, false )
}

string function GetMenuHeader()
{
	bool openInviting = IsSendOpenInviteTrue()
	return (openInviting ? "#MENU_HEADER_INVITE_ROOM" : "#MENU_HEADER_FIND_GAME")
}

void function OnOpenPlaylistMixtapeMenu()
{
	StopMatchmaking()
	////

	ParsePlaylistInfos()

	UI_SetPresentationType( ePresentationType.NO_MODELS )

	bool openInviting = IsSendOpenInviteTrue()

	Hud_SetText( file.menuTitle, GetMenuHeader() )

	var pbRui = Hud_GetRui( file.playButton )
	RuiSetBool( pbRui, "bigPresentation", true )
	RuiSetImage( pbRui, "itemImage", $"rui/menu/gametype_select/mixtape_play_image" )
	RuiSetString( pbRui, "title", "#MATCHMAKING_MIXTAPE_PLAY_BUTTON" )

	const bool DO_SHOW_PICK_BUTTON = false
	Hud_SetVisible( file.pickButton, DO_SHOW_PICK_BUTTON )
	if ( DO_SHOW_PICK_BUTTON )
	{
		SetButtonRuiText( file.pickButton, "#MATCHMAKING_MIXTAPE_CHOOSE_OPTION" )
		SetNamedRuiBool( file.pickButton, "showThinBorder", true )

		// SetNamedRuiBool( file.pickButton, "isNew", mixtapeVersionIsNew )
	}

	bool mixtapeVersionIsNew = IsMixtapeVersionNew()
	Hud_SetVisible( file.notifyNewTitle, mixtapeVersionIsNew )


	SetupPromoButtons()
	SetupChecklistIconButtons()

	if ( pplInfo.promo[PROMO_SLOT_COUNT - 1].playlistName.len() > 0 && pplInfo.promo[PROMO_SLOT_COUNT - 1].imageOverride.len() == 0 )
	{
		var pveRui = Hud_GetRui( file.pveButton )
		RuiSetBool( pveRui, "bigPresentation", true )
		RuiSetImage( pveRui, "itemImage", $"rui/menu/gametype_select/pve_play_image" )
	}

	RefreshSearchCount()

	SetChecklistIconButtonsVisible( true )

	RefreshDescriptionTitle( false )

	thread DelayedSetFocusThread( file.playButton )
}

bool function IsDialogUp()
{
	bool result = IsDialog( uiGlobal.activeMenu )
	return result
}

void function DelayedSetFocusThread( var item )
{
	WaitEndFrame()
	if ( IsDialogUp() )
		return

	Hud_SetFocused( item )
}

void function OnPromoButtonClick( var button )
{
	int buttonID = int( Hud_GetScriptID( button ) )

	CloseAllDialogs()

	string playlistName = pplInfo.promo[buttonID].playlistName
	array<var> refreshButtons	// empty

	SetNextAutoMatchmakingPlaylist( "" )
	bool didStartMatchmaking = PlaylistButton_Click_Internal( button, playlistName, refreshButtons )
	if ( didStartMatchmaking )
		SetNextAutoMatchmakingPlaylist( playlistName )
}


void function DoPlaylistInfoDialog( string playlistName )
{
	if ( IsDialogUp() )
		return

	string titleText = GetPlaylistVarOrUseValue( playlistName, "name", "#UNKNOWN_PLAYLIST_NAME" )
	string descText = GetPlaylistVarOrUseValue( playlistName, "description", "#UNKNOWN_PLAYLIST_NAME" )

	DialogData dialogData
	dialogData.header = titleText
	dialogData.message = descText
	dialogData.noChoiceWithNavigateBack = true

	AddDialogButton( dialogData, "#OK" )

	OpenDialog( dialogData )
}

string function pldn( array<string> pl, int index )
{
	string playlistName = pl[index]
	string playlistDisplayName = GetPlaylistVarOrUseValue( playlistName, "name", "#UNKNOWN_PLAYLIST_NAME" )
	return Localize( playlistDisplayName )
}

string function BuildPlayWarningMessageTop( array<string> pl )
{
	int playlistCount = pl.len()
	switch ( playlistCount )
	{
		case 0:
		return Localize( "#MATCHMAKING_MIXTAPE_WARN_BODY_TOP_00" )
		case 1:
		return Localize( "#MATCHMAKING_MIXTAPE_WARN_BODY_TOP_01", pldn(pl,0) )
		case 2:
		return Localize( "#MATCHMAKING_MIXTAPE_WARN_BODY_TOP_02", pldn(pl,0), pldn(pl,1) )
		case 3:
		return Localize( "#MATCHMAKING_MIXTAPE_WARN_BODY_TOP_03", pldn(pl,0), pldn(pl,1), pldn(pl,2) )
		case 4:
		return Localize( "#MATCHMAKING_MIXTAPE_WARN_BODY_TOP_04", pldn(pl,0), pldn(pl,1), pldn(pl,2), pldn(pl,3) )
		case 5:
		return Localize( "#MATCHMAKING_MIXTAPE_WARN_BODY_TOP_05", pldn(pl,0), pldn(pl,1), pldn(pl,2), pldn(pl,3), pldn(pl,4) )
		case 6:
		return Localize( "#MATCHMAKING_MIXTAPE_WARN_BODY_TOP_06", pldn(pl,0), pldn(pl,1), pldn(pl,2), pldn(pl,3), pldn(pl,4), pldn(pl,5) )
		case 7:
		return Localize( "#MATCHMAKING_MIXTAPE_WARN_BODY_TOP_07", pldn(pl,0), pldn(pl,1), pldn(pl,2), pldn(pl,3), pldn(pl,4), pldn(pl,5), pldn(pl,6) )
		case 8:
		return Localize( "#MATCHMAKING_MIXTAPE_WARN_BODY_TOP_08", pldn(pl,0), pldn(pl,1), pldn(pl,2), pldn(pl,3), pldn(pl,4), pldn(pl,5), pldn(pl,6), pldn(pl,7) )
		case 9:
		return Localize( "#MATCHMAKING_MIXTAPE_WARN_BODY_TOP_09", pldn(pl,0), pldn(pl,1), pldn(pl,2), pldn(pl,3), pldn(pl,4), pldn(pl,5), pldn(pl,6), pldn(pl,7), pldn(pl,8) )
		default:
		return Localize( "#MATCHMAKING_MIXTAPE_WARN_BODY_TOP_MAX", pldn(pl,0), pldn(pl,1), pldn(pl,2), pldn(pl,3), pldn(pl,4), pldn(pl,5), pldn(pl,6), pldn(pl,7), pldn(pl,8) )
	}
	unreachable
}

void function DoPlayButtonWarningDialog( array<string> activePlaylists, bool andThenPlay )
{
	if ( IsDialogUp() )
		return

	string messageTop = BuildPlayWarningMessageTop( activePlaylists )

	DialogData dialogData
	dialogData.header = "#MENU_HEADER_PLAY"
	dialogData.message = messageTop + Localize( "#MATCHMAKING_MIXTAPE_WARN_BODY_BOTTOM" )
	dialogData.noChoiceWithNavigateBack = true

	if ( andThenPlay )
	{
		AddDialogButton( dialogData, "#MATCHMAKING_MIXTAPE_WARN_OK", DoPlayButtonAction )
		AddDialogButton( dialogData, "#MATCHMAKING_MIXTAPE_WARN_OKNEVERAGAIN", DoPlayButtonActionWithWarningDisable )
	}
	else
	{
		AddDialogButton( dialogData, "#MATCHMAKING_MIXTAPE_WARN_OK" )
	}

	AddDialogFooter( dialogData, "#B_BUTTON_BACK" )

	OpenDialog( dialogData )
}

void function PlayRightClickSound()
{
	EmitUISound( "Menu.Accept" )
}

void function OnPromoButtonFocus( var button )
{
	file.isOnPlaylistCheckboxButton = false
	file.isOnPromoButton = true
	file.isOnPlayButton = false

	int buttonID = int( Hud_GetScriptID( button ) )
	string descText = ResolvePlaylistDescription(
		pplInfo.promo[buttonID].playlistName,
		pplInfo.promo[buttonID].descOverride,
		pplInfo.promo[buttonID].searchingCount )
	Hud_SetText( file.focusDescription, descText )
	file.isShowingPlayButtonDescription = false
}

void function OnPromoButtonFocusLost( var button )
{
}

void function BouncePlayNoteText( bool bounceUp )
{
	var playRui = Hud_GetRui( file.playButton )
	RuiSetGameTime( playRui, "playlistNoteBounceTime", Time() )
	RuiSetBool( playRui, "playlistNoteBounceUp", bounceUp )
}

bool function IsValidMixtapePlaylistTokenString( string s )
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

void function DoPlayButtonAction_Internal( array<string> activePlaylists )
{
	if ( activePlaylists.len() <= 0 )
	{
		thread DelayedSetFocusThread( file.checklistIconButtons[0] )
		return
	}
	string playlistsCS = ConvertStringArrayToCSS( activePlaylists )

	CloseActiveMenu()

	printt( "Setting match_playlist to '" + playlistsCS + "' from playlist menu" )
	SetNextAutoMatchmakingPlaylist( playlistsCS )
	if ( IsSendOpenInviteTrue() )
	{
		if ( IsValidMixtapePlaylistTokenString( playlistsCS ) )
			ClientCommand( "openinvite playlist " + playlistsCS )
	}
	else
		StartMatchmakingPlaylists( playlistsCS )
}

void function DoPlayButtonAction()
{
	array<string> activePlaylists = GetActiveChecks()
	if ( activePlaylists.len() == 0 )
		return

	DoPlayButtonAction_Internal( activePlaylists )
}

void function DoPlayButtonActionWithWarningDisable()
{
	array<string> activePlaylists = GetActiveChecks()
	if ( activePlaylists.len() == 0 )
		return

	SetConVarBool( "match_mixtape_warnOnPlay", false )
	DoPlayButtonAction_Internal( activePlaylists )
}

void function OnPlayButtonClick( var button )
{
	CloseAllDialogs()

	array<string> activePlaylists = GetActiveChecks()
	if ( activePlaylists.len() == 0 )
	{
		thread DelayedSetFocusThread( file.checklistIconButtons[0] )
		return
	}

	bool warnOnPlay = GetConVarBool( "match_mixtape_warnOnPlay" )
	if ( warnOnPlay )
	{
		DoPlayButtonWarningDialog( activePlaylists, true )
		return
	}

	DoPlayButtonAction_Internal( activePlaylists )
}

void function OnPlayButtonFocus( var button )
{
	file.isOnPlaylistCheckboxButton = false
	file.isOnPromoButton = false
	file.isOnPlayButton = true

	Hud_SetText( file.focusDescription, GetPlayButtonDescription() )
	file.isShowingPlayButtonDescription = true
}

void function OnPlayButtonFocusLost( var button )
{
	file.isOnPlayButton = false
}

void function OnPickButtonClick( var button )
{
	AdvanceMenu( file.checklistMenu )
}

void function OnPickButtonFocus( var button )
{
}



//////////////////////////
//////////////////////////

const string CHECKLIST_MENU_NAME = "PlaylistMixtapeChecklistMenu"
void function InitPlaylistMixtapeChecklistMenu()
{
	file.checklistMenu = GetMenu( CHECKLIST_MENU_NAME )

	for ( int idx = 0; idx < CHECKLIST_SLOT_COUNT; ++idx )
	{
		string btnName = ("BtnPlaylistCheck" + format( "%02d", idx ))
		var button = Hud_GetChild( file.checklistMenu, btnName )

		file.checklistButtons.append( button )

		AddButtonEventHandler( button, UIE_GET_FOCUS, OnChecklistButtonFocus )
		AddButtonEventHandler( button, UIE_CLICK, OnChecklistButtonClick )
	}

	AddMenuEventHandler( file.checklistMenu, eUIEvent.MENU_OPEN, OnOpenPlaylistMixtapeChecklistMenu )
	AddMenuFooterOption( file.checklistMenu, BUTTON_A, "#A_BUTTON_SELECT" )
	AddMenuFooterOption( file.checklistMenu, BUTTON_B, "#B_BUTTON_BACK", "#BACK" )
}

void function UpdateChecklistButtonsThread()
{
	while ( GetTopNonDialogMenu() == GetMenu( CHECKLIST_MENU_NAME ) )
	{
		if ( GetUIPlayer() )
		{
			int length = file.checklistButtons.len()
			for( int idx = 0; idx < length; ++idx )
			{
				var button = file.checklistButtons[idx]
				var buttonRui = Hud_GetRui( button )
				string playlistName = pplInfo.checks[idx].playlistName
				if ( playlistName.len() == 0 )
					continue

				bool isLocked = pplInfo.checks[idx].isServerLocked || PlaylistShouldShowAsLocked( playlistName )
				RuiSetBool( buttonRui, "isLocked", isLocked )

				RuiSetBool( buttonRui, "isChecked", pplInfo.checks[idx].isChecked )
			}

		}
		WaitFrame()
	}
}

void function SetupChecklistButtons()
{
	file.checklistButtonsFirstVisibleIndex = -1
	int length = file.checklistButtons.len()
	for( int idx = 0; idx < length; ++idx )
	{
		var button = file.checklistButtons[idx]
		var buttonRui = Hud_GetRui( button )
		string playlistName = pplInfo.checks[idx].playlistName

		if ( playlistName.len() == 0 )
		{
			Hud_SetVisible( button, false )
			continue
		}

		Hud_SetVisible( button, true )
		if ( file.checklistButtonsFirstVisibleIndex < 0 )
			file.checklistButtonsFirstVisibleIndex = idx

		asset playlistThumbnail = SafeGetPlaylistThumbnailImage( playlistName, pplInfo.checks[idx].imageOverride )
		RuiSetImage( buttonRui, "checkImage", playlistThumbnail )

		string playlistDisplayName = ResolvePlaylistTitle( playlistName, pplInfo.checks[idx].titleOverride )
		SetButtonRuiText( button, playlistDisplayName )
	}

	thread UpdateChecklistButtonsThread()
}

void function OnOpenPlaylistMixtapeChecklistMenu()
{
	SetupChecklistButtons()

	file.activeChecksOnOpen = GetActiveChecks()

	// Clear "New!":
	{
		int versionNow = GetMixtapeMatchmakingVersion()
		SetConVarInt( "match_mixtape_version", versionNow )
	}

	if ( file.checklistButtonsFirstVisibleIndex >= 0 )
		thread DelayedSetFocusThread( file.checklistButtons[file.checklistButtonsFirstVisibleIndex] )
}

void function OnChecklistButtonFocus( var button )
{
	int buttonID = int( Hud_GetScriptID( button ) )

	string playlistName = pplInfo.checks[buttonID].playlistName

	asset playlistImage = SafeGetPlaylistImage( playlistName, pplInfo.checks[buttonID].imageOverride )
	RuiSetImage( Hud_GetRui( Hud_GetChild( file.checklistMenu, "PlaylistImage" ) ), "basicImage", playlistImage )

	string displayName = ResolvePlaylistTitle( playlistName, pplInfo.checks[buttonID].titleOverride )
	Hud_SetText( Hud_GetChild( file.checklistMenu, "PlaylistDescriptionTitle" ), displayName )

	string descText = ResolvePlaylistDescription(
		playlistName,
		pplInfo.checks[buttonID].descOverride,
		pplInfo.checks[buttonID].searchingCount )
	Hud_SetText( Hud_GetChild( file.checklistMenu, "PlaylistDescription" ), descText )
}

void function OnChecklistButtonClick( var button )
{
	int buttonID = int( Hud_GetScriptID( button ) )
	if ( pplInfo.checks[buttonID].isServerLocked || PlaylistShouldShowAsLocked( pplInfo.checks[buttonID].playlistName ) )
		return

	pplInfo.checks[buttonID].isChecked = !(pplInfo.checks[buttonID].isChecked)
	WriteCheckDisablesToConvar()
}

void function WriteCheckDisablesToConvar()
{
	string result = ""
	bool foundADisable = false
	int checksCount = pplInfo.checks.len()
	for ( int idx = 0; idx < checksCount; ++idx )
	{
		string playlistName = pplInfo.checks[idx].playlistName
		if ( (playlistName.len() > 0) && !pplInfo.checks[idx].isChecked )
		{
			if ( !foundADisable )
				foundADisable = true
			else
				result += ","
			result += playlistName
		}
	}

	SetConVarString( "match_mixtape_unchecked", result )

	int convarVersionOld = GetConVarInt( "match_mixtape_unchecked_version" )
	int convarVersionNow = int( Code_GetCurrentPlaylistVarOrUseValue( "mixtape_checkbox_memory_version", "-1" ) )
	if ( convarVersionOld != convarVersionNow )
		SetConVarInt( "match_mixtape_unchecked_version", convarVersionNow )
}

array<string> function GetCheckDisablesFromConvar()
{
	int convarVersionUsed = GetConVarInt( "match_mixtape_unchecked_version" )
	int convarVersionNow = int( Code_GetCurrentPlaylistVarOrUseValue( "mixtape_checkbox_memory_version", "-1" ) )

	string convarVal = (convarVersionUsed == convarVersionNow) ? GetConVarString( "match_mixtape_unchecked" ) : ""
	array<string> result = split( convarVal, "," )
	return result
}

array<string> function GetActiveChecks_Internal( bool excludeIfLocked )
{
	array<string> result

	int count = pplInfo.checks.len()
	for ( int idx = 0; idx < count; ++idx )
	{
		string playlistName = pplInfo.checks[idx].playlistName
		if ( playlistName.len() <= 0 )
			continue

		if ( !pplInfo.checks[idx].isChecked )
			continue

		if ( excludeIfLocked && (pplInfo.checks[idx].isServerLocked || PlaylistShouldShowAsLocked( playlistName )) )
			continue

		result.append( playlistName )
	}

	return result
}

array<string> function GetActiveChecks()
{
	return GetActiveChecks_Internal( true )
}

string function ConvertStringArrayToCSS( array<string> strArray )
{
	string result = ""
	bool usedOne = false
	int count = strArray.len()
	for ( int idx = 0; idx < count; ++idx )
	{
		string thisStr = strArray[idx]
		if ( (thisStr.len() > 0) )
		{
			if ( !usedOne )
				usedOne = true
			else
				result += ","
			result += thisStr
		}
	}

	return result
}

string function GetPlayButtonDescription()
{
	string message = BuildPlayWarningMessageTop( GetActiveChecks() )
	string descText = message + Localize( "#MATCHMAKING_MIXTAPE_WARN_BODY_BOTTOM" )

	return descText
}

string function GetPlaylistDescription( string playlistName )
{
	return GetPlaylistVarOrUseValue( playlistName, "description", "#UNKNOWN_PLAYLIST_NAME" )
}

void function PrintPlaylistAvailability()
{
	printt( "!!!!!!!!!!!!!!!!!!!!!!! PrintPlaylistAvailability() called with party size", GetPartySize() )
	printt( "!!!!!!!!!!!!!!!!!!!!!!!     aitdm:", CanPlaylistFitMyParty( "aitdm" ) )
	printt( "!!!!!!!!!!!!!!!!!!!!!!!     at:   ", CanPlaylistFitMyParty( "at" ) )
	printt( "!!!!!!!!!!!!!!!!!!!!!!!     cp:   ", CanPlaylistFitMyParty( "cp" ) )
	printt( "!!!!!!!!!!!!!!!!!!!!!!!     lts:  ", CanPlaylistFitMyParty( "lts" ) )
	printt( "!!!!!!!!!!!!!!!!!!!!!!!     ctf:  ", CanPlaylistFitMyParty( "ctf" ) )
	printt( "!!!!!!!!!!!!!!!!!!!!!!!     ps:   ", CanPlaylistFitMyParty( "ps" ) )
	printt( "!!!!!!!!!!!!!!!!!!!!!!!     ffa:  ", CanPlaylistFitMyParty( "ffa" ) )
}
