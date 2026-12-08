on captureState(fileName)
    set screenshotDir to system attribute "FILETRIAGE_SCREENSHOT_DIR"
    do shell script "screencapture -x " & quoted form of (screenshotDir & "/" & fileName)
    log "Captured " & fileName
end captureState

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
set screenshotDir to system attribute "FILETRIAGE_SCREENSHOT_DIR"
if screenshotDir is "" then error "FILETRIAGE_SCREENSHOT_DIR is required"
do shell script "mkdir -p " & quoted form of screenshotDir

tell application "System Events"
    tell process "FileTriage"
        set frontmost to true
        delay 2
        my captureState("01-launch.png")

        -- The sample button was visually verified at this position on the hosted
        -- runner. SwiftUI does not consistently expose it to System Events.
        click at {533, 536}
        delay 6
        my captureState("02-sample-plan.png")

        -- The app's own keyboard shortcut opens its confirmation sheet.
        keystroke return using {command down}
        delay 3
        my captureState("03-organize-confirmation.png")
        keystroke return
        delay 8
        -- Applying a batch opens History and selects a recorded move.
        my captureState("04-history-organized.png")

        -- Review and perform conditional recovery of the generated files.
        keystroke "z" using {command down}
        delay 3
        my captureState("05-recovery-review.png")
        click at {711, 609}
        delay 8
        my captureState("06-recovered-history.png")

        -- Show the Pro offer and restore control without simulating a purchase.
        click menu item "FileTriage Pro…" of menu "FileTriage" of menu bar 1
        delay 4
        my captureState("07-pro-offer.png")
        key code 53
    end tell
end tell
