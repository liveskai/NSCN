global function AddNorthstarCustomMatchSettingsMenu
global function SetNextMatchSettingsCategory

const string SETTING_ITEM_TEXT = "                           " // this is long enough to be the same size as the textentry field

struct {
	string currentCategory
	
	table< int, int > enumRealValues
} file

void function AddNorthstarCustomMatchSettingsMenu()
{
	AddMenu( "CustomMatchSettingsMenu", $"resource/ui/menus/custom_match_settings.menu", InitNorthstarCustomMatchSettingsMenu, "#MENU_MATCH_SETTINGS" )
}

void function SetNextMatchSettingsCategory( string category )
{
	file.currentCategory = category
	Hud_SetText( Hud_GetChild( GetMenu( "CustomMatchSettingsMenu" ), "Title" ), Localize( "#MENU_MATCH_SETTINGS_SUBMENU", Localize( category ) ) )
	print( "Category: " + category )
	
	file.enumRealValues.clear()
}

void function InitNorthstarCustomMatchSettingsMenu()
{
	AddMenuEventHandler( GetMenu( "CustomMatchSettingsMenu" ), eUIEvent.MENU_OPEN, OnNorthstarCustomMatchSettingsMenuOpened )
	AddMenuFooterOption( GetMenu( "CustomMatchSettingsMenu" ), BUTTON_B, "#B_BUTTON_BACK", "#BACK" )
	
	foreach ( var button in GetElementsByClassname( GetMenu( "CustomMatchSettingsMenu" ), "MatchSettingButton" ) )
	{	
		// it's not possible to clear dialoglists, so we have to hack together stuff that effectively recreates their functionality
		Hud_DialogList_AddListItem( button, SETTING_ITEM_TEXT, "prev" )
		Hud_DialogList_AddListItem( button, SETTING_ITEM_TEXT, "main" )
		Hud_DialogList_AddListItem( button, SETTING_ITEM_TEXT, "next" )
		
		AddButtonEventHandler( button, UIE_CHANGE, OnSettingButtonPressed  )
	}
	
	foreach ( var textPanel in GetElementsByClassname( GetMenu( "CustomMatchSettingsMenu" ), "MatchSettingTextEntry" ) )
		Hud_AddEventHandler( textPanel, UIE_LOSE_FOCUS, SendTextPanelChanges )
}

void function OnNorthstarCustomMatchSettingsMenuOpened()
{
	array<var> buttons = GetElementsByClassname( GetMenu( "CustomMatchSettingsMenu" ), "MatchSettingButton" )
	array<var> textPanels = GetElementsByClassname( GetMenu( "CustomMatchSettingsMenu" ), "MatchSettingTextEntry" )

	foreach ( var button in buttons )
	{
		Hud_SetEnabled( button, false )
		Hud_SetVisible( button, false )
	}
	
	foreach ( var textPanel in textPanels )
	{
		Hud_SetEnabled( textPanel, false )
		Hud_SetVisible( textPanel, false )
	}
	
	int i = 0;
	foreach ( CustomMatchSettingContainer setting in GetPrivateMatchCustomSettingsForCategory( file.currentCategory ) )
	{
		if ( i >= buttons.len() || i >= textPanels.len() )
			break

		Hud_SetEnabled( buttons[ i ], true )
		Hud_SetVisible( buttons[ i ], true )
		Hud_SetText( buttons[ i ], setting.localizedName )
		Hud_SetDialogListSelectionValue( buttons[ i ], "main" )
		
		Hud_SetEnabled( textPanels[ i ], true )
		Hud_SetVisible( textPanels[ i ], true )
		
		// manually resolve default gamemode/playlist vars since game won't do it for us if we aren't using GetCurrentPlaylistVar
		string gamemode = PrivateMatch_GetSelectedMode()
		if ( gamemode != "speedball" ) // hack since lf is weird
			gamemode = GetPlaylistGamemodeByIndex( gamemode, 0 )
		
		string gamemodeVar = GetGamemodeVarOrUseValue( PrivateMatch_GetSelectedMode(), setting.playlistVar, setting.defaultValue )
		string playlistVar = GetPlaylistVarOrUseValue( PrivateMatch_GetSelectedMode(), setting.playlistVar, setting.defaultValue )
		
		if ( playlistVar != gamemodeVar && playlistVar == setting.defaultValue )
			playlistVar = gamemodeVar

		if ( setting.isEnumSetting )
		{
			// setup internal state for enums 
			int enumIndex = int ( max( 0, setting.enumValues.find( playlistVar ) ) )
			
			file.enumRealValues[ int( Hud_GetScriptID( textPanels[ i ] ) ) ] <- enumIndex
			if ( enumIndex >= 0 && enumIndex < setting.enumNames.len() )
				Hud_SetText( textPanels[ i ], setting.enumNames[ enumIndex ] )
		}
		else
			Hud_SetText( textPanels[ i ], playlistVar )
					
		i++
	}
}

void function OnSettingButtonPressed( var button )
{
	int scriptId = int( Hud_GetScriptID( button ) )
	array<CustomMatchSettingContainer> settings = GetPrivateMatchCustomSettingsForCategory( file.currentCategory )
	array<var> textPanels = GetElementsByClassname( GetMenu( "CustomMatchSettingsMenu" ), "MatchSettingTextEntry" )
	if ( scriptId < 0 || scriptId >= settings.len() || scriptId >= textPanels.len() )
		return

	CustomMatchSettingContainer setting = settings[ scriptId ]
	var textPanel = textPanels[ scriptId ]
	
	if ( setting.isEnumSetting )
	{
		string selectionVal = Hud_GetDialogListSelectionValue( button )
		if ( selectionVal == "main" )
			return

		if ( setting.enumValues.len() == 0 || setting.enumNames.len() == 0 || !( scriptId in file.enumRealValues ) )
		{
			Hud_SetDialogListSelectionValue( button, "main" )
			return
		}
						
		int enumVal = file.enumRealValues[ scriptId ]
		if ( selectionVal == "next" ) // enum val += 1
			 enumVal = ( enumVal + 1 ) % setting.enumValues.len()
		else // enum val -= 1
		{
			enumVal--
			if ( enumVal < 0 || enumVal >= setting.enumValues.len() )
				enumVal = setting.enumValues.len() - 1
		}
		
		file.enumRealValues[ scriptId ] = enumVal
		if ( enumVal >= 0 && enumVal < setting.enumNames.len() )
			Hud_SetText( textPanel, setting.enumNames[ enumVal ] )
		
		string playlistVar = SanitizePrivateMatchCommandArg( setting.playlistVar )
		string enumValue = SanitizePrivateMatchCommandArg( setting.enumValues[ enumVal ] )
		if ( playlistVar != "" )
			ClientCommand( "PrivateMatchSetPlaylistVarOverride \"" + playlistVar + "\" \"" + enumValue + "\"" )
	}
	else
	{
		// this doesn't work for some reason
		Hud_SetFocused( textPanel )
	}
	
	Hud_SetDialogListSelectionValue( button, "main" )
}

string function SanitizePrivateMatchCommandArg( string raw )
{
	string clean = ""
	for ( int i = 0; i < raw.len(); i++ )
	{
		string ch = raw.slice( i, i + 1 )
		if ( ch == ";" || ch == "\"" || ch == "\r" || ch == "\n" )
			continue
		clean += ch
	}
	return clean
}

void function SendTextPanelChanges( var textPanel ) 
{
	int scriptId = int( Hud_GetScriptID( textPanel ) )
	array<CustomMatchSettingContainer> settings = GetPrivateMatchCustomSettingsForCategory( file.currentCategory )
	if ( scriptId < 0 || scriptId >= settings.len() )
		return

	CustomMatchSettingContainer setting = settings[ scriptId ]
	
	// enums don't need to do this
	if ( !setting.isEnumSetting )
	{
		string playlistVar = SanitizePrivateMatchCommandArg( setting.playlistVar )
		string value = SanitizePrivateMatchCommandArg( Hud_GetUTF8Text( textPanel ) )
		if ( playlistVar != "" )
			ClientCommand( "PrivateMatchSetPlaylistVarOverride \"" + playlistVar + "\" \"" + value + "\"" )
	}
}