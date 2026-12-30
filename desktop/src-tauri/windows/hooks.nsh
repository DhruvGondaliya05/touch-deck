; Scoped Windows Defender Firewall hooks for Touch Deck v1.0.
; Allows inbound UDP port 47830 strictly from the local subnet (LocalSubnet)
; for this executable only, and removes the rule cleanly on uninstall.

!macro NSIS_HOOK_POSTINSTALL
  DetailPrint "Configuring scoped local Wi-Fi firewall rule for Touch Deck (UDP 47830)..."
  nsExec::ExecToLog 'netsh advfirewall firewall delete rule name="Touch Deck (UDP 47830)"'
  nsExec::ExecToLog 'netsh advfirewall firewall add rule name="Touch Deck (UDP 47830)" dir=in action=allow protocol=UDP localport=47830 program="$INSTDIR\touch-deck-desktop.exe" remoteip=LocalSubnet profile=any enable=yes'
!macroend

!macro NSIS_HOOK_PREUNINSTALL
  DetailPrint "Removing Touch Deck Windows Firewall rule..."
  nsExec::ExecToLog 'netsh advfirewall firewall delete rule name="Touch Deck (UDP 47830)"'
!macroend
