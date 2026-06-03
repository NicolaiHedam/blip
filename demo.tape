# vhs tape for the snitchr demo GIF.  Render with:  vhs demo.tape
Output demo.gif
Require snitchr

Set Shell bash
Set FontSize 16
Set Width 1000
Set Height 640
Set Padding 22
Set Theme "Catppuccin Mocha"
Set Framerate 24

# --- clean prompt + predictable PATH (hidden from the recording) ---
Hide
Type "export PATH=$HOME/.local/bin:$PATH" Enter
Type "cd $(mktemp -d)" Enter
Type 'export PS1="\[\033[35m\]snitchr\[\033[0m\] \[\033[90m\]❯\[\033[0m\] "' Enter
Type "clear" Enter
Show

Sleep 600ms
Type "# snitchr — terminal notifications for Claude Code" Sleep 400ms Enter
Sleep 800ms

Type "snitchr status" Sleep 500ms Enter
Sleep 2.6s

Type "snitchr test task.complete" Sleep 500ms Enter
Sleep 2.2s

Type "snitchr test session.start" Sleep 500ms Enter
Sleep 2.2s

Type "snitchr rotation" Sleep 500ms Enter
Sleep 2.2s

Type "snitchr help" Sleep 500ms Enter
Sleep 3.5s

Type "# every status gets its own random sound + a labelled desktop banner" Sleep 400ms Enter
Sleep 2.5s
