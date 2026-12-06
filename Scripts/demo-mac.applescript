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

set screenshotDir to (system attribute "FILETRIAGE_SCREENSHOT_DIR")
if screenshotDir is missing value or screenshotDir is "" then set screenshotDir to "/tmp/filetriage-screenshots"
do shell script "mkdir -p " & quoted form of screenshotDir
on captureState(fileName)
    do shell script "screencapture -x " & quoted form of ((system attribute "FILETRIAGE_SCREENSHOT_DIR") & "/" & fileName)
end captureState

tell application "System Events"
    tell process "FileTriage"
        set frontmost to true
        delay 2
        my captureState("01-launch.png")
        set foundSample to false
        repeat with elementRef in (entire contents of window 1)
            try
                if role of elementRef is "AXButton" and name of elementRef is "Try with sample files" then
                    click elementRef
                    set foundSample to true
                    exit repeat
                end if
            end try
        end repeat
        if not foundSample then error "Sample files button not found; interactive demo cannot proceed"
        delay 5
        my captureState("02-sample-files.png")
        if exists (first button whose name is "Scan folder") then click (first button whose name is "Scan folder")
        delay 4
        keystroke "r" using {command down}
        delay 3
        my captureState("03-scan-plan.png")
        if exists menu item "Review & organize" of menu "Organize" of menu bar 1 then click menu item "Review & organize" of menu "Organize" of menu bar 1
        delay 4
        my captureState("04-review-plan.png")
        if exists (first button whose name contains "Organize") then click (first button whose name contains "Organize")
        delay 8
        my captureState("05-organized.png")
        if exists (first button whose name is "History") then click (first button whose name is "History")
        delay 5
        my captureState("06-history.png")
        if exists (first button whose name contains "Review recovery") then click (first button whose name contains "Review recovery")
        delay 5
        my captureState("07-recovery.png")
        if exists (first button whose name contains "Recover") then click (first button whose name contains "Recover")
        delay 8
        if exists (first button whose name is "History") then click (first button whose name is "History")
    end tell
end tell
