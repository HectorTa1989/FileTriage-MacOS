on waitForProcess(appName, secondsToWait)
    tell application "System Events"
        repeat secondsToWait times
            if exists process appName then return true
            delay 1
        end repeat
    end tell
    return false
end waitForProcess

if not waitForProcess("FileTriage", 20) then error "FileTriage did not launch"

tell application "System Events"
    tell process "FileTriage"
        set frontmost to true
        delay 2
        if exists (first button whose name is "Try with sample files") then click (first button whose name is "Try with sample files")
        delay 5
        if exists (first button whose name is "Scan folder") then click (first button whose name is "Scan folder")
        delay 4
        keystroke "r" using {command down}
        delay 3
        if exists menu item "Review & organize" of menu "Organize" of menu bar 1 then click menu item "Review & organize" of menu "Organize" of menu bar 1
        delay 4
        if exists (first button whose name contains "Organize") then click (first button whose name contains "Organize")
        delay 8
        if exists (first button whose name is "History") then click (first button whose name is "History")
        delay 5
        if exists (first button whose name contains "Review recovery") then click (first button whose name contains "Review recovery")
        delay 5
        if exists (first button whose name contains "Recover") then click (first button whose name contains "Recover")
        delay 8
        if exists (first button whose name is "History") then click (first button whose name is "History")
    end tell
end tell
