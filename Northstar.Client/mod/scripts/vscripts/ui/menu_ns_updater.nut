untyped

global function NSUpdater_Init
global function NSUpdater_StartMainMenuWatcher
global function NSUpdater_StopMainMenuWatcher
global function NSUpdater_OpenPromptIfAvailable

global enum eNSUpdateStatus
{
	IDLE = 0,
	CHECKING_MANIFEST = 1,
	UP_TO_DATE = 2,
	UPDATE_AVAILABLE = 3,
	REQUESTING_GRANTS = 4,
	DOWNLOADING = 5,
	VERIFYING = 6,
	EXTRACTING = 7,
	APPLYING_HOT_RELOAD = 8,
	READY_TO_RESTART = 9,
	APPLIED_HOT_RELOAD = 10,
	CANCELLED = 11,
	ERROR = 12
}

struct
{
	bool initialized = false
	bool watcherRunning = false
	bool dialogOpen = false
	bool progressDialogRunning = false
	bool notifiedHotReload = false
	string lastPromptedVersion = ""
	string lastInMatchNoticedVersion = ""
	bool lastInMatchNoticedRequired = false
	string lastShownError = ""
} file

void function NSUpdater_Init()
{
	if ( file.initialized )
		return
	file.initialized = true
	RegisterSignal( "NSUpdater_StopWatcher" )
	thread NSUpdater_RunWatcher()
}

bool function IsInActiveMatch()
{
	return IsConnected() && !IsLobby()
}

bool function CanShowUpdateDialogNow()
{
	if ( IsInActiveMatch() )
		return false

	if ( IsDialog( uiGlobal.activeMenu ) )
		return false

	var topMenu = GetTopNonDialogMenu()
	if ( topMenu == null )
		return false

	if ( !IsConnected() && topMenu == GetMenu( "MainMenu" ) )
		return true

	if ( IsLobby() && IsFullyConnected() &&
		( topMenu == GetMenu( "LobbyMenu" ) || topMenu == GetMenu( "PrivateLobbyMenu" ) ) &&
		!uiGlobal.EOGOpenInLobby )
	{
		if ( AreWeMatchmaking() )
			return false
		if ( !NSUpdateIsRequired() && NSMatchmakingCanRejoinActiveMatch() )
			return false
		return true
	}

	return false
}

void function MaybeNotifyUpdateInMatch( int status )
{
	if ( !IsFullyConnected() || IsLobby() )
		return

	if ( NSUpdateIsDismissed() )
		return

	if ( status != eNSUpdateStatus.UPDATE_AVAILABLE && status != eNSUpdateStatus.READY_TO_RESTART )
		return

	string targetVer = NSUpdateGetTargetVersion()
	if ( targetVer == "" )
		return

	bool required = NSUpdateIsRequired()
	if ( targetVer == file.lastInMatchNoticedVersion && ( !required || file.lastInMatchNoticedRequired ) )
		return

	file.lastInMatchNoticedVersion = targetVer
	file.lastInMatchNoticedRequired = required

	string title = Localize( required ? "#NS_UPDATE_REQUIRED_TITLE" : "#NS_UPDATE_AVAILABLE_TITLE" )
	string body = Localize( required ? "#NS_UPDATE_NOTICE_INMATCH_REQUIRED" : "#NS_UPDATE_NOTICE_INMATCH", targetVer )
	int kind = required ? 2 : 0
	NSShowNotice( title, body, kind, 12.0 )
}

void function NSUpdater_RunWatcher()
{
	if ( file.watcherRunning )
		return
	file.watcherRunning = true

	EndSignal( uiGlobal.signalDummy, "NSUpdater_StopWatcher" )
	OnThreadEnd(
		function() : ()
		{
			file.watcherRunning = false
		}
	)

	while ( true )
	{
		wait 0.25

		if ( file.dialogOpen )
		{
			if ( !IsDialog( uiGlobal.activeMenu ) && !file.progressDialogRunning )
				file.dialogOpen = false
			else
				continue
		}

		int status = NSUpdateGetStatus()

		if ( IsInActiveMatch() )
		{
			MaybeNotifyUpdateInMatch( status )
			continue
		}

		if ( !CanShowUpdateDialogNow() )
			continue

		if ( status != eNSUpdateStatus.ERROR )
			file.lastShownError = ""

		if ( status == eNSUpdateStatus.UPDATE_AVAILABLE && !NSUpdateIsDismissed() )
		{
			string targetVer = NSUpdateGetTargetVersion()
			if ( NSUpdateIsRequired() || targetVer != file.lastPromptedVersion )
			{
				file.lastPromptedVersion = targetVer
				OpenUpdateAvailableDialog()
			}
		}
		else if ( ( status == eNSUpdateStatus.REQUESTING_GRANTS ||
			status == eNSUpdateStatus.DOWNLOADING ||
			status == eNSUpdateStatus.VERIFYING ||
			status == eNSUpdateStatus.EXTRACTING ||
			status == eNSUpdateStatus.APPLYING_HOT_RELOAD ) && !file.progressDialogRunning )
		{
			thread RunUpdateProgressDialog()
		}
		else if ( status == eNSUpdateStatus.READY_TO_RESTART && !NSUpdateIsDismissed() )
		{
			OpenRestartToApplyDialog()
		}
		else if ( status == eNSUpdateStatus.APPLIED_HOT_RELOAD && !file.notifiedHotReload )
		{
			file.notifiedHotReload = true
			OpenHotReloadDoneDialog()
		}
		else if ( status == eNSUpdateStatus.ERROR && NSUpdateIsRequired() )
		{
			string errKey = NSUpdateGetError()
			if ( errKey == "" )
				errKey = "__unknown__"
			if ( errKey != file.lastShownError )
			{
				file.lastShownError = errKey
				OpenUpdateErrorDialog()
			}
		}
	}
}

void function NSUpdater_StartMainMenuWatcher()
{
	NSUpdater_Init()
	if ( !file.watcherRunning )
		thread NSUpdater_RunWatcher()
}

void function NSUpdater_StopMainMenuWatcher()
{
	// Keep the updater watcher alive across MainMenu, mp_lobby, and active matches so mid-match
	// updates show a non-intrusive ImGui notice and prompt once the player returns to mp_lobby.
}

void function NSUpdater_OpenPromptIfAvailable()
{
	if ( IsInActiveMatch() )
		return

	if ( file.dialogOpen && !IsDialog( uiGlobal.activeMenu ) && !file.progressDialogRunning )
		file.dialogOpen = false

	if ( file.dialogOpen || file.progressDialogRunning )
		return

	int status = NSUpdateGetStatus()
	if ( status == eNSUpdateStatus.UPDATE_AVAILABLE || status == eNSUpdateStatus.CANCELLED )
		OpenUpdateAvailableDialog()
	else if ( status == eNSUpdateStatus.READY_TO_RESTART )
		OpenRestartToApplyDialog()
	else if ( status == eNSUpdateStatus.ERROR )
		OpenUpdateErrorDialog()
}

string function FormatSizeKB( int kb )
{
	if ( kb < 1024 )
		return format( "%d KB", kb )
	float mb = float( kb ) / 1024.0
	return format( "%.1f MB", mb )
}

// Keep the stock dialog inside the safe area, including CJK and multi-line release notes.
string function UpdateSummary( string value )
{
	int end = minint( value.len(), 180 )
	int lines = 1
	for ( int i = 0; i < end; i++ )
	{
		if ( value[i] == 10 )
			lines++
		if ( lines > 3 )
			end = i
	}
	if ( end == value.len() )
		return value
	while ( end > 0 && (value[end] & 192) == 128 )
		end--
	return value.slice( 0, end ) + "..."
}

void function OpenUpdateAvailableDialog()
{
	file.dialogOpen = true

	bool required = NSUpdateIsRequired()
	bool requiresRestart = NSUpdateRequiresRestart()
	string curVer = NSUpdateGetCurrentVersion()
	string targetVer = NSUpdateGetTargetVersion()
	string sizeText = FormatSizeKB( NSUpdateGetTotalKB() )
	string notes = UpdateSummary( NSUpdateGetReleaseNotes() )

	string modeHint = requiresRestart ? Localize( "#NS_UPDATE_MODE_RESTART" ) : Localize( "#NS_UPDATE_MODE_HOTRELOAD" )
	string body = Localize( "#NS_UPDATE_AVAILABLE_BODY", curVer, targetVer, sizeText, modeHint )
	if ( notes != "" )
		body = body + "\n\n" + notes

	DialogData dialogData
	dialogData.image = $"rui/menu/common/northstarcn_logo"
	dialogData.header = required ? "#NS_UPDATE_REQUIRED_TITLE" : "#NS_UPDATE_AVAILABLE_TITLE"
	dialogData.message = body
	dialogData.forceChoice = true

	AddDialogButton( dialogData, "#NS_UPDATE_NOW", void function() {
		file.dialogOpen = false
		file.notifiedHotReload = false
		if ( NSUpdateStartDownload() )
			thread RunUpdateProgressDialog()
		else
			NSUpdateCheckNow()
	} )

	if ( required )
	{
		AddDialogButton( dialogData, "#QUIT", void function() {
			file.dialogOpen = false
			ClientCommand( "quit" )
		} )
	}
	else
	{
		AddDialogButton( dialogData, "#NS_UPDATE_LATER", void function() {
			file.dialogOpen = false
			NSUpdateDismiss()
		} )
	}

	OpenDialog( dialogData )
}

void function RunUpdateProgressDialog()
{
	if ( file.progressDialogRunning )
		return

	file.progressDialogRunning = true
	file.dialogOpen = true

	OnThreadEnd(
		function() : ()
		{
			file.progressDialogRunning = false
		}
	)

	DialogData dialogData
	dialogData.header = Localize( "#NS_UPDATE_PROGRESS_TITLE" )
	dialogData.message = Localize( "#NS_UPDATE_STAGE_REQUESTING" )
	// The stock spinner and image occupy the same slot. Use the badge with the current operation as the title.
	dialogData.image = $"rui/menu/common/northstarcn_logo"
	dialogData.forceChoice = true

	AddDialogButton( dialogData, "#CANCEL", void function() {
		if ( NSUpdateCanCancel() )
			NSUpdateCancel()
	} )

	OpenDialog( dialogData )

	var menu = GetMenu( "Dialog" )
	var header = Hud_GetChild( menu, "DialogHeader" )
	var body = GetSingleElementByClassname( menu, "DialogMessageClass" )

	string targetVer = NSUpdateGetTargetVersion()
	array<var> buttons = GetElementsByClassname( menu, "DialogButtonClass" )
	int lastStage = -1
	int lastKB = -1

	while ( true )
	{
		int status = NSUpdateGetStatus()
		if ( status != eNSUpdateStatus.REQUESTING_GRANTS &&
			status != eNSUpdateStatus.DOWNLOADING &&
			status != eNSUpdateStatus.VERIFYING &&
			status != eNSUpdateStatus.EXTRACTING &&
			status != eNSUpdateStatus.APPLYING_HOT_RELOAD )
		{
			break
		}

		int kb = NSUpdateGetDownloadedKB()
		if ( IsDialogActive( dialogData ) && ( status != lastStage || kb != lastKB ) )
		{
			lastStage = status
			lastKB = kb
			if ( !NSUpdateCanCancel() && buttons.len() > 0 )
				Hud_Hide( buttons[0] )
			int pct = NSUpdateGetProgressPercent()
			string dlText = FormatSizeKB( NSUpdateGetDownloadedKB() )
			string totalText = FormatSizeKB( NSUpdateGetTotalKB() )

			switch ( status )
			{
				case eNSUpdateStatus.REQUESTING_GRANTS:
					Hud_SetText( header, Localize( "#NS_UPDATE_PROGRESS_TITLE" ) )
					Hud_SetText( body, Localize( "#NS_UPDATE_STAGE_REQUESTING" ) )
					break

				case eNSUpdateStatus.DOWNLOADING:
					Hud_SetText( header, Localize( "#NS_UPDATE_PROGRESS_TITLE_PCT", string( pct ) ) )
					Hud_SetText( body, Localize( "#NS_UPDATE_STAGE_DOWNLOADING", targetVer, dlText, totalText ) )
					break

				case eNSUpdateStatus.VERIFYING:
					Hud_SetText( header, Localize( "#NS_UPDATE_STAGE_VERIFYING_TITLE" ) )
					Hud_SetText( body, Localize( "#NS_UPDATE_STAGE_VERIFYING_BODY", targetVer ) )
					break

				case eNSUpdateStatus.EXTRACTING:
					Hud_SetText( header, Localize( "#NS_UPDATE_STAGE_EXTRACTING_TITLE" ) )
					Hud_SetText( body, Localize( "#NS_UPDATE_STAGE_EXTRACTING_BODY", targetVer ) )
					break

				case eNSUpdateStatus.APPLYING_HOT_RELOAD:
					Hud_SetText( header, Localize( "#NS_UPDATE_STAGE_APPLYING_TITLE" ) )
					Hud_SetText( body, Localize( "#NS_UPDATE_STAGE_APPLYING_BODY", targetVer ) )
					break
			}
		}

		WaitFrame()
	}

	if ( IsDialogActive( dialogData ) )
		CloseActiveMenu()
	else if ( IsDialog( uiGlobal.activeMenu ) )
	{
		file.dialogOpen = false
		file.progressDialogRunning = false
		return
	}

	file.dialogOpen = false
	file.progressDialogRunning = false

	int finalStatus = NSUpdateGetStatus()
	if ( finalStatus == eNSUpdateStatus.READY_TO_RESTART )
	{
		OpenRestartToApplyDialog()
	}
	else if ( finalStatus == eNSUpdateStatus.APPLIED_HOT_RELOAD )
	{
		file.notifiedHotReload = true
		OpenHotReloadDoneDialog()
	}
	else if ( finalStatus == eNSUpdateStatus.ERROR )
	{
		OpenUpdateErrorDialog()
	}
	else if ( finalStatus == eNSUpdateStatus.CANCELLED && NSUpdateIsRequired() )
	{
		OpenUpdateAvailableDialog()
	}
}

void function OpenRestartToApplyDialog()
{
	file.dialogOpen = true

	DialogData dialogData
	dialogData.image = $"rui/menu/common/northstarcn_logo"
	dialogData.header = "#NS_UPDATE_RESTART_TITLE"
	dialogData.message = Localize( "#NS_UPDATE_RESTART_BODY", NSUpdateGetTargetVersion() )
	dialogData.forceChoice = true

	AddDialogButton( dialogData, "#NS_UPDATE_RESTART_NOW", void function() {
		file.dialogOpen = false
		if ( !NSUpdateRestartToApply() )
			OpenUpdateErrorDialog()
	} )

	if ( !NSUpdateIsRequired() )
	{
		AddDialogButton( dialogData, "#NS_UPDATE_LATER", void function() {
			file.dialogOpen = false
			NSUpdateDismiss()
		} )
	}
	else
	{
		AddDialogButton( dialogData, "#QUIT", void function() {
			file.dialogOpen = false
			ClientCommand( "quit" )
		} )
	}

	OpenDialog( dialogData )
}

void function OpenHotReloadDoneDialog()
{
	file.dialogOpen = true

	DialogData dialogData
	dialogData.image = $"rui/menu/common/northstarcn_logo"
	dialogData.forceChoice = true
	dialogData.header = "#NS_UPDATE_HOTRELOAD_DONE_TITLE"
	dialogData.message = Localize( "#NS_UPDATE_HOTRELOAD_DONE_BODY", NSUpdateGetTargetVersion() )

	AddDialogButton( dialogData, "#OK", void function() {
		file.dialogOpen = false
	} )

	OpenDialog( dialogData )
}

void function OpenUpdateErrorDialog()
{
	file.dialogOpen = true

	string rawErr = NSUpdateGetError()
	file.lastShownError = ( rawErr != "" ) ? rawErr : "__unknown__"

	string err = rawErr
	if ( err == "" )
		err = Localize( "#NS_UPDATE_ERROR_UNKNOWN" )

	string detail = UpdateSummary( err )
	string installerUrl = NSUpdateGetInstallerUrl()
	if ( installerUrl != "" && detail.find( installerUrl ) == null )
		detail = detail + "\n" + installerUrl

	DialogData dialogData
	dialogData.image = $"ui/menu/common/dialog_error"
	dialogData.header = "#NS_UPDATE_ERROR_TITLE"
	dialogData.message = Localize( "#NS_UPDATE_ERROR_BODY", detail )
	dialogData.forceChoice = true

	AddDialogButton( dialogData, "#NS_UPDATE_RETRY", void function() {
		file.dialogOpen = false
		file.lastShownError = ""
		if ( NSUpdateStartDownload() )
			thread RunUpdateProgressDialog()
		else
			NSUpdateCheckNow()
	} )

	if ( NSUpdateIsRequired() )
	{
		AddDialogButton( dialogData, "#QUIT", void function() {
			file.dialogOpen = false
			ClientCommand( "quit" )
		} )
	}
	else
	{
		AddDialogButton( dialogData, "#OK", void function() {
			file.dialogOpen = false
			NSUpdateDismiss()
		} )
	}

	OpenDialog( dialogData )
}
