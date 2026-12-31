global function nscnRuiPrecache

void function nscnRuiPrecache()
{
	RegisterSignal( "NSCN_Identity" )
	AddCallback_OnClientScriptInit( NSCN_OnClientScriptInit )
}

void function NSCN_OnClientScriptInit( entity player )
{
	if ( !IsValid( player ) || player != GetLocalClientPlayer() )
		return

	thread NSCN_IdentityThread( player )
}

bool function NSCN_IsUnconnectedName( string name )
{
	if ( name == "" || name == "#UNCONNECTED_PLAYER_NAME" )
		return true

	string localizedUnconnected = Localize( "#UNCONNECTED_PLAYER_NAME" )
	return localizedUnconnected != "" && name == localizedUnconnected
}

string function NSCN_ResolveLocalPlayerName( entity player )
{
	if ( IsValid( player ) )
	{
		string playerName = player.GetPlayerName()
		if ( !NSCN_IsUnconnectedName( playerName ) )
			return playerName
	}

	string cvarName = GetConVarString( "name" )
	if ( !NSCN_IsUnconnectedName( cvarName ) )
		return cvarName

	return ""
}

string function NSCN_FormatIdentityText( entity player )
{
	string version = NSUpdateGetCurrentVersion()
	string name = NSCN_ResolveLocalPlayerName( player )
	string uid = NSGetLocalPlayerUID()

	if ( name != "" )
		return "NSCN Client v" + version + "  " + name + " (" + uid + ")"

	return "NSCN Client v" + version + " (" + uid + ")"
}

void function NSCN_IdentityThread( entity player )
{
	player.Signal( "NSCN_Identity" )
	player.EndSignal( "NSCN_Identity" )
	player.EndSignal( "OnDestroy" )

	var rui = RuiCreate( $"ui/cockpit_console_text_top_left.rpak", clGlobal.topoFullScreen, RUI_DRAW_HUD, -1 )
	OnThreadEnd( void function() : ( rui ) { RuiDestroyIfAlive( rui ) } )

	RuiSetInt( rui, "lineNum", 1 )
	RuiSetFloat( rui, "msgFontSize", 20 )
	RuiSetFloat2( rui, "msgPos", <0.02, 0.0, 0.0> )
	RuiSetFloat( rui, "msgAlpha", 0.6 )
	RuiSetFloat3( rui, "msgColor", <0.8, 0.8, 0.8> )

	string lastText = ""
	while ( IsValid( player ) )
	{
		string text = NSCN_FormatIdentityText( player )
		if ( text != lastText )
		{
			RuiSetString( rui, "msgText", text )
			lastText = text
		}

		if ( !NSCN_IsUnconnectedName( player.GetPlayerName() ) )
			wait 5.0
		else
			wait 0.5
	}
}
