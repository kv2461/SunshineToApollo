#Requires AutoHotkey v2.0
; Type __TM (two underscores, then capital T M) anywhere to open Task Manager.
; Handy when streaming from a Steam Deck, tablet or phone, where Ctrl+Alt+Del is hard to press.
; Restarts itself as admin so Task Manager can see and end admin apps too.
if (!A_IsAdmin) {
    Run('*RunAs "' A_AhkPath '" /restart "' A_ScriptFullPath '"')
    ExitApp
}

; C = case-sensitive, ? = works in the middle of other text, * = no Enter/space needed,
; B0 = don't erase automatically (erased below instead).
#Hotstring C
:?*B0:__TM::{
    Send("{BS 3}")
    Run("taskmgr.exe")
}
#Hotstring End
