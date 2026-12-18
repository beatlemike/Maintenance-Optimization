#!/bin/zsh --no-rcs

####################################################################################################
#
# macOS Maintenance Optimization
#
####################################################################################################
#
# Description
#
#   Shows a swiftDialog checklist of maintenance and cleanup tasks, runs the selected ones with
#   live progress, then offers a restart if one is recommended.
#
#   Test mode runs the full UI but skips every task and the restart.
#
####################################################################################################
#
# HISTORY
#
#   Version 1.0.0, 12.17.2026, Mike Fredette (@beatlemike)
#
####################################################################################################

####################################################################################################
#
# Global Variables
#
####################################################################################################

# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# Jamf Parameters
# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #

test_mode="${4:-"false"}"               # Test mode (eg: true skips all tasks and the restart)

# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# swiftDialog
# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #

dialog_binary="/usr/local/bin/dialog"
dialog_command_file="/var/tmp/dialog_maintenance_optimization.log"
dialog_pid=""

# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# Dialog Appearance
# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #

dialog_title="macOS Maintenance Optimization"
banner_color="colour=#000080"
dialog_icon="SF=wrench.and.screwdriver"

# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# Maintenance Tasks
# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #

# Each task is "Label|functionName|checked by default"
maintenance_tasks=(
	"Clear User Caches|clearUserCaches|true"
	"Clear Temporary Files|clearTempFiles|true"
	"Rotate System Logs|rotateSystemLogs|true"
	"Flush DNS Cache|flushDNS|true"
	"Check Network Status|checkNetworkStatus|true"
	"Clear Quick Look Cache|clearQuickLook|true"
	"Clear Logs & Crash Reports|clearLogs|false"
	"Clear Font Caches & Restart Font Server|clearFontCaches|false"
	"Rebuild locate Database|rebuildLocateDatabase|false"
	"Rebuild Launch Services|rebuildLaunchServices|false"
	"Reset Home Folder Permissions|resetHomePermissions|false"
	"Rebuild Spotlight Index|rebuildSpotlight|false"
	"Verify Startup Disk|verifyDisk|false"
	"Empty Trash|emptyTrash|false"
)

selected_tasks=()
restart_recommended="false"
failed_count=0

# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# User
# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #

# Get the logged in user, their home folder, and their UID
logged_in_user=$(/usr/bin/stat -f %Su /dev/console)
user_home=$(/usr/bin/dscl . -read "/Users/$logged_in_user" NFSHomeDirectory | /usr/bin/awk '{print $2}')
logged_in_uid=$(/usr/bin/id -u "$logged_in_user" 2>/dev/null)

# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# Logging
# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #

# Use the user's Logs folder if someone's logged in, otherwise the system Logs folder
if [[ -z "$logged_in_user" || "$logged_in_user" == "root" || "$logged_in_user" == "loginwindow" ]]; then
	log_dir="/Library/Logs/ORG"
else
	log_dir="$user_home/Library/Logs/ORG"
fi
log_name="macOS Maintenance Optimization $(/bin/date "+%Y-%m-%d %H.%M.%S").log"
logfile="$log_dir/$log_name"

####################################################################################################
#
# Functions
#
####################################################################################################

# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# Logging
# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #

# Logs a timestamped message to terminal
logMe() {
	local msg="$1"
	local notimestamp="$2"

	if [[ -z "$msg" || -n "$notimestamp" ]]; then
		echo "$msg"
		[[ -n "$logfile" ]] && echo "$msg" >> "$logfile"
		return
	fi

	local ts
	ts=$(date "+%b %e %T")

	echo "$ts $msg"
	[[ -n "$logfile" ]] && echo "$ts $msg" >> "$logfile"
}

# Logs a success message
logSuccess() {
	logMe "✅ $1"
}

# Logs a warning message
logWarn() {
	logMe "⚠️ $1"
}

# Logs an error message
logError() {
	logMe "❌ $1"
}

# Logs the closing banner and exits with the given code
exitScript() {
	logMe ""
	logMe "================================================================" "banner"
	if [[ "$1" -eq 0 ]]; then
		logMe " ✅ macOS Maintenance Optimization Complete" "banner"
	else
		logMe " ❌ macOS Maintenance Optimization Failed ($1)" "banner"
	fi
	logMe "================================================================" "banner"

	exit "$1"
}

# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# Helpers
# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #

# Returns success if a real user is logged in
userLoggedIn() {
	[[ -n "$logged_in_user" && "$logged_in_user" != "root" && "$logged_in_user" != "loginwindow" ]]
}

# Runs a command as the logged in user
runAsUser() {
	/bin/launchctl asuser "$logged_in_uid" /usr/bin/sudo -u "$logged_in_user" "$@"
}

# Returns the free space on the startup disk in MB
getFreeSpace() {
	/bin/df -m / | /usr/bin/awk 'NR==2 {print $4}'
}

# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# swiftDialog
# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #

# Shows the task checklist and saves the checked tasks to selected_tasks (returns 2 on Cancel)
showTaskPicker() {
	local task label task_function task_default dialog_output dialog_exit
	local checkbox_args=()

	for task in "${maintenance_tasks[@]}"; do
		IFS="|" read -r label task_function task_default <<< "$task"
		if [[ "$task_default" == "true" ]]; then
			checkbox_args+=(--checkbox "$label,checked")
		else
			checkbox_args+=(--checkbox "$label")
		fi
	done

	dialog_output=$("$dialog_binary" \
		--icon "$dialog_icon" \
		--bannerimage "$banner_color" \
		--bannertitle "$dialog_title" \
		--messageposition top \
		--message "Choose the maintenance tasks to run on this Mac. Some tasks recommend a restart when finished." \
		"${checkbox_args[@]}" \
		--checkboxstyle switch \
		--button1text "Run" \
		--button2text "Cancel" \
		--json \
		--moveable \
		--ontop \
		--height 620 \
		--width 720)
	dialog_exit=$?

	[[ "$dialog_exit" -eq 2 ]] && return 2

	for task in "${maintenance_tasks[@]}"; do
		IFS="|" read -r label task_function task_default <<< "$task"
		if [[ $(echo "$dialog_output" | /usr/bin/jq -r --arg key "$label" '.[$key]') == "true" ]]; then
			selected_tasks+=("$task")
		fi
	done
	return 0
}

# Opens the progress window with a list item for each selected task
showProgress() {
	local task label task_function task_default
	local listitem_args=()

	for task in "${selected_tasks[@]}"; do
		IFS="|" read -r label task_function task_default <<< "$task"
		listitem_args+=(--listitem "$label,status=pending")
	done

	/bin/rm -f "$dialog_command_file"
	/usr/bin/touch "$dialog_command_file"

	"$dialog_binary" \
		--icon "$dialog_icon" \
		--bannerimage "$banner_color" \
		--bannertitle "$dialog_title" \
		--messageposition top \
		--message "Running maintenance. Please don't restart or shut down until it's finished." \
		"${listitem_args[@]}" \
		--progress "${#selected_tasks[@]}" \
		--progresstext "Starting..." \
		--button1text "Please Wait" \
		--button1disabled \
		--commandfile "$dialog_command_file" \
		--moveable \
		--ontop \
		--height 620 \
		--width 720 &
	dialog_pid=$!
	/bin/sleep 1
}

# Sends a command to the progress window
dialogUpdate() {
	[[ -n "$dialog_pid" ]] && echo "$1" >> "$dialog_command_file"
}

# Enables the Done button and waits for the user to close the progress window
finishProgress() {
	[[ -z "$dialog_pid" ]] && return
	dialogUpdate "progresstext: Maintenance complete. Freed about $1 MB."
	dialogUpdate "button1text: Done"
	dialogUpdate "button1: enable"
	wait "$dialog_pid"
}

# Asks the user to restart now or later and restarts gracefully if they choose to
promptRestart() {
	"$dialog_binary" \
		--icon "$dialog_icon" \
		--bannerimage "$banner_color" \
		--bannertitle "$dialog_title" \
		--messageposition top \
		--message "Some of the maintenance tasks work best after a restart. Save your work, then restart now?" \
		--button1text "Restart Now" \
		--button2text "Later" \
		--moveable \
		--ontop \
		--height 300 \
		--width 720
	restart_choice=$?

	if [[ "$restart_choice" -eq 0 && "$test_mode" == "true" ]]; then
		logMe "TEST: User chose to restart, skipping"
	elif [[ "$restart_choice" -eq 0 ]]; then
		logSuccess "User chose to restart"
		runAsUser /usr/bin/osascript -e 'tell application "loginwindow" to «event aevtrrst»'
	else
		logWarn "User chose to restart later"
	fi
}

# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# Cleanup Tasks
# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #

# Clears the Library/Caches folder for every user account
clearUserCaches() {
	local user_dir user_name

	for user_dir in /Users/*; do
		user_name=$(/usr/bin/basename "$user_dir")
		[[ "$user_name" == "Shared" || "$user_name" == "Guest" ]] && continue
		if [[ -d "$user_dir/Library/Caches" ]]; then
			/usr/bin/find "$user_dir/Library/Caches" -mindepth 1 -delete 2>/dev/null
			logMe "Cleared caches for $user_name"
		fi
	done
	restart_recommended="true"
	return 0
}

# Clears the temp and cache folders in /private/var/folders and /private/tmp
clearTempFiles() {
	local temp_dir

	for temp_dir in /private/var/folders/*/*/C /private/var/folders/*/*/T; do
		[[ -d "$temp_dir" ]] && /usr/bin/find "$temp_dir" -mindepth 1 -delete 2>/dev/null
	done
	/usr/bin/find /private/tmp -mindepth 1 -delete 2>/dev/null
	logMe "Removed temp files"
	restart_recommended="true"
	return 0
}

# Deletes user and system logs and crash reports (skips ORG logs)
clearLogs() {
	local user_dir

	for user_dir in /Users/*; do
		[[ -d "$user_dir/Library/Logs" ]] || continue
		/usr/bin/find "$user_dir/Library/Logs" -type f ! -path "*/Logs/ORG/*" -delete 2>/dev/null
	done
	/usr/bin/find /Library/Logs -type f ! -path "/Library/Logs/ORG/*" -delete 2>/dev/null
	logMe "Removed logs and crash reports"
	return 0
}

# Force rotates the system logs listed in /etc/newsyslog.conf and /etc/newsyslog.d
rotateSystemLogs() {
	if [[ ! -x /usr/sbin/newsyslog ]]; then
		logWarn "newsyslog not found on this macOS, skipping"
		return 2
	fi
	/usr/sbin/newsyslog -F >/dev/null 2>&1
}

# Flushes the DNS cache
flushDNS() {
	/usr/bin/dscacheutil -flushcache && /usr/bin/killall -HUP mDNSResponder
}

# Logs the primary network interface and IP, then checks that the internet is reachable
checkNetworkStatus() {
	local primary_interface ip_address

	primary_interface=$(/sbin/route get default 2>/dev/null | /usr/bin/awk '/interface:/ {print $2}')
	if [[ -z "$primary_interface" ]]; then
		logError "No active network connection"
		return 1
	fi
	ip_address=$(/usr/sbin/ipconfig getifaddr "$primary_interface")
	logMe "Primary interface: $primary_interface"
	logMe "IP address: $ip_address"

	if /usr/bin/curl -s -o /dev/null --max-time 5 https://www.apple.com; then
		logMe "Internet is reachable"
	else
		logWarn "Couldn't reach apple.com"
	fi
	return 0
}

# Resets the logged in user's Quick Look thumbnail cache
clearQuickLook() {
	if ! userLoggedIn; then
		logWarn "No user logged in, skipping"
		return 2
	fi
	runAsUser /usr/bin/qlmanage -r cache >/dev/null 2>&1
}

# Empties the logged in user's Trash
emptyTrash() {
	if ! userLoggedIn; then
		logWarn "No user logged in, skipping"
		return 2
	fi
	/usr/bin/find "$user_home/.Trash" -mindepth 1 -delete 2>/dev/null
	logMe "Emptied Trash for $logged_in_user"
	return 0
}

# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# Rebuild Tasks
# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #

# Deletes the system and user font caches, then restarts the font server (fontd)
clearFontCaches() {
	/usr/bin/find /private/var/folders -maxdepth 4 -type d -name "com.apple.FontRegistry" -exec /bin/rm -rf {} + 2>/dev/null
	/bin/rm -rf /Library/Caches/com.apple.ATS
	logMe "Removed font caches"

	/usr/bin/killall fontd 2>/dev/null
	logMe "Restarted the font server"
	restart_recommended="true"
	return 0
}

# Rebuilds the locate database
rebuildLocateDatabase() {
	if [[ ! -x /usr/libexec/locate.updatedb ]]; then
		logWarn "locate.updatedb not found, skipping"
		return 2
	fi
	/usr/libexec/locate.updatedb >/dev/null 2>&1
}

# Rebuilds the Launch Services database (fixes duplicate "Open With" entries and wrong app icons)
rebuildLaunchServices() {
	local lsregister="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"

	if ! userLoggedIn; then
		logWarn "No user logged in, skipping"
		return 2
	fi
	runAsUser "$lsregister" -r -domain local -domain system -domain user || return 1
	restart_recommended="true"
	return 0
}

# Resets permissions and ACLs on the logged in user's home folder
resetHomePermissions() {
	if ! userLoggedIn; then
		logWarn "No user logged in, skipping"
		return 2
	fi
	/usr/sbin/diskutil resetUserPermissions / "$logged_in_uid" >/dev/null 2>&1
}

# Erases and rebuilds the Spotlight index for the startup disk (reindexes in the background)
rebuildSpotlight() {
	/usr/bin/mdutil -E / >/dev/null 2>&1
}

# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# Disk Tasks
# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #

# Verifies the startup disk and logs the result
verifyDisk() {
	local verify_output verify_exit

	verify_output=$(/usr/sbin/diskutil verifyVolume / 2>&1)
	verify_exit=$?
	logMe "$(echo "$verify_output" | /usr/bin/tail -1)"
	return "$verify_exit"
}

####################################################################################################
#
# Do The Thing
#
####################################################################################################

/bin/mkdir -p "$log_dir"
[[ "$log_dir" == "$user_home"* ]] && /usr/sbin/chown -R "$logged_in_user" "$log_dir"
logMe ""

# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# Begin Log
# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #

logMe "================================================================" "banner"
logMe " macOS Maintenance Optimization" "banner"
logMe "================================================================" "banner"
logMe ""

# Make sure the script is running as root
if [[ $(/usr/bin/id -u) -ne 0 ]]; then
	logError "This script must be run as root"
	exitScript 1
fi

logSuccess "Logged in user: $logged_in_user"
logSuccess "User home: $user_home"
logMe ""

# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# Task Selection
# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #

logMe "----------------------------------------------------------------" "banner"
logMe " Task Selection" "banner"
logMe "----------------------------------------------------------------" "banner"
logMe ""

# Make sure someone's logged in and swiftDialog is installed
if ! userLoggedIn; then
	logError "No user logged in"
	exitScript 1
fi
if [[ ! -x "$dialog_binary" ]]; then
	logError "swiftDialog not found at $dialog_binary"
	exitScript 1
fi

# Strip spaces from the test mode value and make it lowercase
test_mode=$(echo "$test_mode" | /usr/bin/tr -d '[:space:]' | /usr/bin/tr '[:upper:]' '[:lower:]')

if [[ "$test_mode" == "true" ]]; then
	logMe "TEST: No files will be removed and the Mac won't restart"
	dialog_title="TEST MODE | $dialog_title"
	restart_recommended="true"
fi

showTaskPicker
if [[ $? -eq 2 ]]; then
	logWarn "User cancelled"
	exitScript 0
fi

if [[ ${#selected_tasks[@]} -eq 0 ]]; then
	logWarn "No tasks selected"
	exitScript 0
fi

for task in "${selected_tasks[@]}"; do
	logMe "Selected: ${task%%|*}"
done
logMe ""

# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# Run Maintenance
# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #

free_before=$(getFreeSpace)
showProgress

for task in "${selected_tasks[@]}"; do
	IFS="|" read -r label task_function task_default <<< "$task"

	logMe "----------------------------------------------------------------" "banner"
	logMe " $label" "banner"
	logMe "----------------------------------------------------------------" "banner"
	logMe ""

	dialogUpdate "progresstext: $label"
	dialogUpdate "listitem: title: $label, status: wait, statustext: Running..."

	if [[ "$test_mode" == "true" ]]; then
		logMe "TEST: $task_function"
		task_exit=0
	else
		"$task_function"
		task_exit=$?
	fi

	if [[ "$task_exit" -eq 0 ]]; then
		[[ "$test_mode" != "true" ]] && logSuccess "$label complete"
		dialogUpdate "listitem: title: $label, status: success, statustext: Done"
	elif [[ "$task_exit" -eq 2 ]]; then
		logWarn "$label skipped"
		dialogUpdate "listitem: title: $label, status: error, statustext: Skipped"
	else
		logError "$label failed ($task_exit)"
		dialogUpdate "listitem: title: $label, status: fail, statustext: Failed"
		failed_count=$((failed_count + 1))
	fi

	dialogUpdate "progress: increment"
	logMe ""
done

# Work out roughly how much space was freed
free_after=$(getFreeSpace)
space_freed=$((free_after - free_before))
[[ "$space_freed" -lt 0 ]] && space_freed=0
logSuccess "Freed about $space_freed MB"

finishProgress "$space_freed"
/bin/rm -f "$dialog_command_file"

# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# Restart Prompt
# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #

if [[ "$restart_recommended" == "true" ]]; then
	logMe ""
	logMe "----------------------------------------------------------------" "banner"
	logMe " Restart Prompt" "banner"
	logMe "----------------------------------------------------------------" "banner"
	logMe ""

	promptRestart
fi

####################################################################################################
#
# Exit
#
####################################################################################################

if [[ "$failed_count" -gt 0 ]]; then
	logError "$failed_count task(s) failed"
	exitScript 1
fi

exitScript 0