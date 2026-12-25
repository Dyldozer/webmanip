#Requires AutoHotkey v2.0 64-bit
#SingleInstance Force

; PLACEHOLDER for the real ACSR script. Closing Tool's "Open in ACSR" button runs it
; with the account number as the first argument.

account := A_Args.Length ? A_Args[1] : ''

ToolTip(account = '' ? 'No account number was sent.' : 'Account number: ' account)
Sleep(3000)
ExitApp()
