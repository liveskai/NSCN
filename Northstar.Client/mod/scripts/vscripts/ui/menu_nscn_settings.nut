global function AddNSCNSettingsMenu
global function AddNSCNSettingsButtons

struct NSCNSliderSpec
{
	string name
	var sliderCtrl
	var dropButton
	var textEntry
	var unitLabel
	int minVal
	int maxVal
	int stepSize
	bool isPercent
	bool textDirty = false
}

const array<string> NSCN_LANGUAGE_CODES = [
	"auto",
	"schinese",
	"tchinese",
	"english",
	"japanese",
	"french",
	"german",
	"italian",
	"spanish",
	"mspanish",
	"portuguese",
	"russian",
	"polish"
]

struct
{
	var menu
	array<var> options
	array<NSCNSliderSpec> sliders
	table<string, NSCNSliderSpec> slidersByName
	bool editing = false
	bool syncing = false
	string openedLanguage = "auto"
	bool capturedLaunchUltralightGpu = false
	bool launchUltralightGpu = true
} file

void function AddNSCNSettingsMenu()
{
	AddMenu( "NSCNSettingsMenu", $"resource/ui/menus/nscn_settings.menu", InitNSCNSettingsMenu, "#NSCN_TITLE" )
}

// Append both destinations before ComboButtons_Finalize so sizing, expansion and
// remembered controller focus work exactly as they do for Controls / Audio / Video.
void function AddNSCNSettingsButtons( ComboStruct combo, int row, int col )
{
	var nscn = AddComboButton( combo, row, col++, "#NSCN_SETTINGS" )
	Hud_AddEventHandler( nscn, UIE_CLICK, AdvanceMenuEventHandler( GetMenu( "NSCNSettingsMenu" ) ) )

	// Keep the footer shortcut usable with mods that replace the five-column script.
	if ( col >= MAX_COMBO_BUTTON_COLS )
		return

	var menu = combo.menu
	string name = "ButtonRow" + row + "x" + col
	if ( !Hud_HasChild( menu, name ) )
	{
		// Third-party combo_buttons.nut overrides with 5+ cols may call Hud_GetChild unconditionally
		// without honoring prebound comboButtonGrid slots; keep the footer shortcut instead of crashing.
		if ( !( "NSCN_COMBO_BUTTONS_PREBOUND" in getconsttable() ) )
			return

		// Stock combo_buttons.res has only x0..x3. These menus use at most six
		// rows, so reuse the last hidden x3 with its native top-right sibling pin.
		name = "ButtonRow9x3"
		if ( combo.numRows >= MAX_COMBO_BUTTON_ROWS || !Hud_HasChild( menu, name ) )
			return
	}

	var button = Hud_GetChild( menu, name )
	if ( Hud_IsVisible( button ) )
		return

	string label = "#MOD_SETTINGS"
	// In campaign pause, leave space for the objectives pane on narrow screens.
	if ( Hud_HasChild( menu, "VerticleBar" ) )
	{
		var divider = Hud_GetChild( menu, "VerticleBar" )
		float available = float( Hud_GetAbsX( divider ) - Hud_GetAbsX( nscn ) - Hud_GetWidth( nscn ) ) - 16.0
		Hud_SetText( button, label )
		if ( Hud_GetAbsX( divider ) > 0 && Hud_GetWidth( button ) > available )
		{
			label = "#MENU_TITLE_MODS"
			Hud_SetText( button, label )
			if ( Hud_GetWidth( button ) > available )
				return
		}
	}

	Hud_SetPinSibling( button, Hud_GetHudName( nscn ) )
	combo.comboButtonGrid[row][col].button = button
	var mods = AddComboButton( combo, row, col, label )
	Hud_AddEventHandler( mods, UIE_CLICK, AdvanceMenuEventHandler( GetMenu( "ModSettings" ) ) )
}

void function SetSliderControlValue( NSCNSliderSpec spec, float val )
{
	Hud_SliderControl_SetMin( spec.sliderCtrl, val )
	Hud_SliderControl_SetMax( spec.sliderCtrl, val )
	Hud_SliderControl_SetMin( spec.sliderCtrl, float( spec.minVal ) )
	Hud_SliderControl_SetMax( spec.sliderCtrl, float( spec.maxVal ) )
}

void function RegisterSlider( string name, int minVal, int maxVal, int stepSize, bool isPercent )
{
	var sliderCtrl = Hud_GetChild( file.menu, name )
	var dropButton = Hud_GetChild( sliderCtrl, "BtnDropButton" )
	var textEntry = Hud_GetChild( file.menu, "TextEntry_" + name )
	var unitLabel = Hud_GetChild( file.menu, "Unit_" + name )

	NSCNSliderSpec spec
	spec.name = name
	spec.sliderCtrl = sliderCtrl
	spec.dropButton = dropButton
	spec.textEntry = textEntry
	spec.unitLabel = unitLabel
	spec.minVal = minVal
	spec.maxVal = maxVal
	spec.stepSize = stepSize
	spec.isPercent = isPercent
	Hud_SliderControl_SetStepSize( sliderCtrl, float( stepSize ) )
	SetSliderControlValue( spec, float( minVal ) )

	file.sliders.append( spec )
	file.slidersByName[ name ] <- spec

	SetButtonRuiText( dropButton, "#NSCN_OPT_" + name.toupper() )
	AddButtonEventHandler( dropButton, UIE_GET_FOCUS, ShowHelp )
	AddButtonEventHandler( sliderCtrl, UIE_GET_FOCUS, ShowHelp )
	AddButtonEventHandler( textEntry, UIE_GET_FOCUS, ShowHelp )
	AddButtonEventHandler( sliderCtrl, UIE_CHANGE, SliderChanged )
	AddButtonEventHandler( textEntry, UIE_CHANGE, SliderTextChanged )
	AddButtonEventHandler( textEntry, UIE_LOSE_FOCUS, SliderTextCommitted )
}

void function InitNSCNSettingsMenu()
{
	var menu = GetMenu( "NSCNSettingsMenu" )
	file.menu = menu
	AddMenuEventHandler( menu, eUIEvent.MENU_OPEN, OnOpen )
	AddMenuEventHandler( menu, eUIEvent.MENU_CLOSE, OnClose )

	// Use the same native switches, sliders and focus handling as Video. Each control's name is its ConVar.
	file.options = GetElementsByClassname( menu, "NSCNOption" )
	foreach ( var button in file.options )
	{
		string name = Hud_GetHudName( button )
		SetButtonRuiText( button, "#NSCN_OPT_" + name.toupper() )
		AddButtonEventHandler( button, UIE_GET_FOCUS, ShowHelp )
		AddButtonEventHandler( button, UIE_CHANGE, OptionChanged )
	}

	RegisterSlider( "ns_fps_manual", 0, 1000, 5, false )
	RegisterSlider( "ns_fsr_scale", 50, 100, 1, true )
	RegisterSlider( "ns_fsr_sharpness", 0, 100, 5, true )
	RegisterSlider( "ns_netgraph_scale", 50, 200, 5, true )
	RegisterSlider( "ns_ime_scale", 50, 200, 5, true )

	AddMenuFooterOption( menu, BUTTON_A, "#A_BUTTON_SELECT" )
	AddMenuFooterOption( menu, BUTTON_B, "#B_BUTTON_BACK", "#BACK" )
	AddMenuFooterOption( menu, BUTTON_X, PrependControllerPrompts( BUTTON_X, "#MOD_SETTINGS" ), "#MOD_SETTINGS", OpenModSettings )
	AddMenuFooterOption( menu, BUTTON_Y, "#Y_BUTTON_RESTORE_SETTINGS", "#MENU_RESTORE_SETTINGS", ConfirmRestore )
}

int function ClampInt( int val, int minVal, int maxVal )
{
	if ( val < minVal )
		return minVal
	if ( val > maxVal )
		return maxVal
	return val
}

int function ParseDigitsOrNegOne( string raw )
{
	int len = raw.len()
	if ( len == 0 )
		return -1

	int val = 0
	bool hasDigit = false
	for ( int i = 0; i < len; i++ )
	{
		string ch = raw.slice( i, i + 1 )
		if ( ch == " " )
			continue
		var idx = "0123456789".find( ch )
		if ( idx == null )
			return -1
		hasDigit = true
		int digit = expect int( idx )
		if ( val > 100000 )
			val = 100000
		else
			val = val * 10 + digit
	}

	return hasDigit ? val : -1
}

void function ShowHelpByName( string name )
{
	string label = "#NSCN_OPT_" + name.toupper()
	string help = label + "_HELP"
	if ( name == "ns_netgraph_style" )
	{
		int style = GetConVarInt( name )
		if ( style >= 0 && style <= 6 )
			help = "#NSCN_STYLE_HELP_" + string( style )
	}
	else if ( name == "ns_fps_manual" && GetConVarBool( "ns_fps_follow_refresh" ) )
	{
		help = "#NSCN_MANUAL_HINT"
	}
	else if ( name == "ns_fsr_scale" && GetConVarInt( "ns_fsr_mode" ) != 5 )
	{
		help = "#NSCN_FSR_SCALE_HINT"
	}
	else if ( name == "ns_fsr_sharpness" && GetConVarInt( "ns_fsr_mode" ) == 0 )
	{
		help = "#NSCN_FSR_SHARP_HINT"
	}
	else if ( name == "ns_ultralight_gpu" && file.capturedLaunchUltralightGpu && GetConVarBool( "ns_ultralight_gpu" ) != file.launchUltralightGpu )
	{
		help = "#NSCN_UL_GPU_RESTART_HINT"
	}

	Hud_SetText( Hud_GetChild( file.menu, "HelpTitle" ), label )
	Hud_SetText( Hud_GetChild( file.menu, "HelpText" ), help )
}

string function GetControlOptionName( var elem )
{
	if ( elem == null )
		return ""
	foreach ( NSCNSliderSpec spec in file.sliders )
	{
		if ( elem == spec.sliderCtrl || elem == spec.dropButton || elem == spec.textEntry )
			return spec.name
	}
	if ( file.options.contains( elem ) )
		return Hud_GetHudName( elem )
	return ""
}

int function FindSliderIndexByCtrl( var sliderCtrl )
{
	for ( int i = 0; i < file.sliders.len(); i++ )
	{
		if ( file.sliders[i].sliderCtrl == sliderCtrl )
			return i
	}
	return -1
}

int function FindSliderIndexByText( var textEntry )
{
	for ( int i = 0; i < file.sliders.len(); i++ )
	{
		if ( file.sliders[i].textEntry == textEntry )
			return i
	}
	return -1
}

void function ShowHelp( var button )
{
	string name = GetControlOptionName( button )
	if ( name == "" )
		return
	ShowHelpByName( name )
}

int function SanitizeManualFPS( int manual )
{
	if ( manual < 0 )
		return 144
	if ( manual > 1000 )
		return 1000
	return manual
}

bool function IsSliderLocked( string name )
{
	if ( name == "ns_fps_manual" )
		return GetConVarBool( "ns_fps_follow_refresh" )
	if ( name == "ns_fsr_scale" )
		return GetConVarInt( "ns_fsr_mode" ) != 5
	if ( name == "ns_fsr_sharpness" )
		return GetConVarInt( "ns_fsr_mode" ) == 0
	if ( name == "ns_ime_scale" )
		return !GetConVarBool( "ns_ime_overlay" )
	return false
}

int function ReadSliderConVarDisplayInt( NSCNSliderSpec spec )
{
	if ( spec.isPercent )
	{
		int pct = int( floor( GetConVarFloat( spec.name ) * 100.0 + 0.5 ) )
		return ClampInt( pct, spec.minVal, spec.maxVal )
	}
	return ClampInt( GetConVarInt( spec.name ), spec.minVal, spec.maxVal )
}

void function UpdateUnitLabel( NSCNSliderSpec spec, int val )
{
	if ( spec.name == "ns_fps_manual" )
		Hud_SetText( spec.unitLabel, val == 0 ? "#NSCN_UNLIMITED" : "FPS" )
	else if ( spec.isPercent )
		Hud_SetText( spec.unitLabel, "%" )
}

void function SyncSliderUI( NSCNSliderSpec spec, int displayVal, bool updateText )
{
	bool prevSyncing = file.syncing
	file.syncing = true
	SetSliderControlValue( spec, float( ClampInt( displayVal, spec.minVal, spec.maxVal ) ) )
	if ( updateText )
	{
		Hud_SetText( spec.textEntry, string( displayVal ) )
		spec.textDirty = false
	}
	UpdateUnitLabel( spec, displayVal )
	file.syncing = prevSyncing
}

void function SyncSliderFromConVar( NSCNSliderSpec spec )
{
	int val = ReadSliderConVarDisplayInt( spec )
	SyncSliderUI( spec, val, true )
}

void function SyncAllSlidersFromConVars()
{
	foreach ( NSCNSliderSpec spec in file.sliders )
		SyncSliderFromConVar( spec )
}

void function ApplySliderValue( NSCNSliderSpec spec, int displayVal )
{
	int clamped = ClampInt( displayVal, spec.minVal, spec.maxVal )
	if ( spec.isPercent )
	{
		SetConVarFloat( spec.name, float( clamped ) / 100.0 )
	}
	else if ( spec.name == "ns_fps_manual" )
	{
		int manual = SanitizeManualFPS( clamped )
		SetConVarInt( "ns_fps_manual", manual )
		if ( !GetConVarBool( "ns_fps_follow_refresh" ) )
			SetConVarInt( "fps_max", manual )
	}
	else
	{
		SetConVarInt( spec.name, clamped )
	}
}

void function SetSliderLocked( NSCNSliderSpec spec, bool locked )
{
	Hud_SetLocked( spec.dropButton, locked )
	Hud_SetEnabled( spec.textEntry, !locked )
	if ( locked )
		Hud_SetColor( spec.unitLabel, 110, 110, 110, 160 )
	else
		Hud_SetColor( spec.unitLabel, 180, 180, 180, 255 )
}

void function SaveSettings()
{
	SavePlayerSettings()
	ClientCommand( "host_writeconfig" )
}

void function RefreshLocks()
{
	bool follow = GetConVarBool( "ns_fps_follow_refresh" )
	SetSliderLocked( file.slidersByName[ "ns_fps_manual" ], follow )
	Hud_SetLocked( Hud_GetChild( file.menu, "ns_frame_pacer" ), !follow && GetConVarInt( "fps_max" ) == 0 )
	int fsrMode = GetConVarInt( "ns_fsr_mode" )
	SetSliderLocked( file.slidersByName[ "ns_fsr_scale" ], fsrMode != 5 )
	SetSliderLocked( file.slidersByName[ "ns_fsr_sharpness" ], fsrMode == 0 )
	Hud_SetLocked( Hud_GetChild( file.menu, "ns_notices_pos" ), !GetConVarBool( "ns_notices" ) )
	bool ime = GetConVarBool( "ns_ime_overlay" )
	Hud_SetLocked( Hud_GetChild( file.menu, "ns_ime_pos" ), !ime )
	SetSliderLocked( file.slidersByName[ "ns_ime_scale" ], !ime )
}

int function LanguageCodeToIndex( string code )
{
	string lower = code.tolower()
	for ( int i = 0; i < NSCN_LANGUAGE_CODES.len(); i++ )
	{
		if ( NSCN_LANGUAGE_CODES[i] == lower )
			return i
	}
	return 0
}

string function LanguageIndexToCode( int idx )
{
	if ( idx < 0 || idx >= NSCN_LANGUAGE_CODES.len() )
		return "auto"
	return NSCN_LANGUAGE_CODES[idx]
}

void function OnOpen()
{
	UI_SetPresentationType( ePresentationType.NO_MODELS )
	// fps_max remains authoritative, including console or launch overrides. Keep the last
	// manual value while following a display.
	file.editing = false
	SetConVarInt( "ns_language_defer_reset", 1 )
	file.openedLanguage = GetConVarString( "ns_language" ).tolower()
	if ( !file.capturedLaunchUltralightGpu )
	{
		file.launchUltralightGpu = GetConVarBool( "ns_ultralight_gpu" )
		file.capturedLaunchUltralightGpu = true
	}
	SetConVarInt( "ns_language_ui", LanguageCodeToIndex( file.openedLanguage ) )
	bool follow = GetConVarFloat( "fps_max" ) < 0.0
	int fps = GetConVarInt( "fps_max" )
	int manual = SanitizeManualFPS( follow ? GetConVarInt( "ns_fps_manual" ) : ( fps < 0 ? 0 : fps ) )
	SetConVarInt( "ns_fps_manual", manual )
	SetConVarBool( "ns_fps_follow_refresh", follow )
	SyncAllSlidersFromConVars()
	RefreshLocks()
	ShowHelpByName( "ns_fps_follow_refresh" )
	file.editing = true
}

void function OptionChanged( var button )
{
	if ( !file.editing )
		return

	string name = Hud_GetHudName( button )
	if ( name == "ns_language_ui" )
	{
		string code = LanguageIndexToCode( GetConVarInt( "ns_language_ui" ) )
		SetConVarString( "ns_language", code )
	}
	else if ( name == "ns_fps_follow_refresh" )
	{
		if ( GetConVarBool( "ns_fps_follow_refresh" ) )
		{
			SetConVarInt( "fps_max", -1 )
		}
		else
		{
			int rawManual = GetConVarInt( "ns_fps_manual" )
			int manual = SanitizeManualFPS( rawManual )
			if ( manual != rawManual )
				SetConVarInt( "ns_fps_manual", manual )
			SetConVarInt( "fps_max", manual )
			SyncSliderUI( file.slidersByName[ "ns_fps_manual" ], manual, true )
		}
	}

	RefreshLocks()
	ShowHelp( button )
}

void function SliderChanged( var sliderCtrl )
{
	if ( !file.editing || file.syncing )
		return
	int idx = FindSliderIndexByCtrl( sliderCtrl )
	if ( idx < 0 )
		return

	NSCNSliderSpec spec = file.sliders[ idx ]
	if ( IsSliderLocked( spec.name ) )
	{
		SyncSliderFromConVar( spec )
		return
	}

	int val = ClampInt( int( floor( Hud_SliderControl_GetCurrentValue( sliderCtrl ) + 0.5 ) ), spec.minVal, spec.maxVal )
	ApplySliderValue( spec, val )
	bool prevSyncing = file.syncing
	file.syncing = true
	Hud_SetText( spec.textEntry, string( val ) )
	spec.textDirty = false
	UpdateUnitLabel( spec, val )
	file.syncing = prevSyncing
	RefreshLocks()
	ShowHelpByName( spec.name )
}

void function SliderTextChanged( var textEntry )
{
	if ( !file.editing || file.syncing )
		return
	int idx = FindSliderIndexByText( textEntry )
	if ( idx < 0 )
		return

	NSCNSliderSpec spec = file.sliders[ idx ]
	if ( IsSliderLocked( spec.name ) )
	{
		SyncSliderFromConVar( spec )
		return
	}

	spec.textDirty = true
	int parsed = ParseDigitsOrNegOne( Hud_GetUTF8Text( textEntry ) )
	if ( parsed < spec.minVal || parsed > spec.maxVal )
		return

	ApplySliderValue( spec, parsed )
	SyncSliderUI( spec, parsed, false )
	RefreshLocks()
	ShowHelpByName( spec.name )
}

void function CommitSliderText( NSCNSliderSpec spec )
{
	if ( !spec.textDirty )
		return

	if ( IsSliderLocked( spec.name ) )
	{
		SyncSliderFromConVar( spec )
		return
	}

	int parsed = ParseDigitsOrNegOne( Hud_GetUTF8Text( spec.textEntry ) )
	if ( parsed < 0 )
	{
		SyncSliderFromConVar( spec )
		return
	}

	int clamped = ClampInt( parsed, spec.minVal, spec.maxVal )
	ApplySliderValue( spec, clamped )
	SyncSliderUI( spec, clamped, true )
	RefreshLocks()
}

void function SliderTextCommitted( var textEntry )
{
	if ( !file.editing || file.syncing )
		return
	int idx = FindSliderIndexByText( textEntry )
	if ( idx < 0 )
		return

	CommitSliderText( file.sliders[ idx ] )
}

void function OnClose()
{
	if ( file.editing )
	{
		foreach ( NSCNSliderSpec spec in file.sliders )
			CommitSliderText( spec )
	}
	file.editing = false
	SetConVarInt( "ns_language_defer_reset", 0 )
	SaveSettings()
	string currentLang = GetConVarString( "ns_language" ).tolower()
	if ( currentLang != file.openedLanguage )
	{
		file.openedLanguage = currentLang
		ClientCommand( "ns_language_apply_ui" )
	}
}

void function OpenModSettings( var button )
{
	AdvanceMenu( GetMenu( "ModSettings" ) )
}

void function ConfirmRestore( var button )
{
	DialogData dialogData
	dialogData.header = "#NSCN_RESET"
	dialogData.message = "#NSCN_RESET_HELP"
	AddDialogButton( dialogData, "#RESTORE", RestoreDefaults )
	AddDialogButton( dialogData, "#CANCEL" )
	OpenDialog( dialogData )
}

void function RestoreDefaults()
{
	file.editing = false
	foreach ( var button in file.options )
		SetConVarToDefault( Hud_GetHudName( button ) )
	foreach ( NSCNSliderSpec spec in file.sliders )
		SetConVarToDefault( spec.name )
	SetConVarToDefault( "ns_language" )
	SetConVarInt( "ns_language_ui", LanguageCodeToIndex( GetConVarString( "ns_language" ) ) )
	SetConVarInt( "fps_max", -1 )
	SyncAllSlidersFromConVars()
	RefreshLocks()
	var focused = GetFocus()
	string focusedName = GetControlOptionName( focused )
	if ( focusedName != "" )
	{
		ShowHelpByName( focusedName )
	}
	else
	{
		var first = Hud_GetChild( file.menu, "ns_fps_follow_refresh" )
		Hud_SetFocused( first )
		ShowHelpByName( "ns_fps_follow_refresh" )
	}
	SaveSettings()
	file.editing = true
}
