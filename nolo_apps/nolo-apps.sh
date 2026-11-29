#!/usr/bin/env bash
# ==============================================================================
# nolo-apps — macOS Antigravity install / identity reset / uninstall manager
# ==============================================================================
# Interactive TUI by default. Scriptable via flags (see --help).
# Destructive steps are listed and confirmed first; --dry-run prints every
# command without executing it.
#
# Identity reset rotates Antigravity's own installation IDs, onboarding cache,
# default project binding, OAuth token and keychain credential. It does NOT
# touch Cursor or any other app.
# ==============================================================================

VERSION="2.1.0"
DMG_URL="https://edgedl.me.gvt1.com/edgedl/release2/j0qc3/antigravity/stable/2.5.5-4923483625488384/darwin-x64/Antigravity%20IDE.dmg"
CLI_URL="https://antigravity.google/cli/install.sh"
IDE_APP="Antigravity IDE.app"

# Antigravity identity / data locations (macOS)
CLI_DIR="$HOME/.gemini/antigravity-cli"
IDE_DIR="$HOME/.gemini/antigravity-ide"
GEMINI_DIR="$HOME/.gemini"
APP_SUPPORT="$HOME/Library/Application Support/antigravity"
CREDENTIAL_SCOPE="$APP_SUPPORT/credential-user-scope"

SHELL_FILES=(
    "$HOME/.zshrc"
    "$HOME/.zprofile"
    "$HOME/.profile"
    "$HOME/.bashrc"
    "$HOME/.bash_profile"
)
KC_SERVICES=(
    "gemini|antigravity"
    "Antigravity Safe Storage|"
    "Antigravity IDE Safe Storage|"
)

DRY_RUN=0
ASSUME_YES=0
RESIDUAL_COUNT=""   # cached for menu redraws; cleared after actions

# ANSI styling
BOLD="\033[1m"; DIM="\033[2m"; RESET="\033[0m"
CYAN="\033[38;5;51m"; PURPLE="\033[38;5;141m"; GREEN="\033[38;5;48m"
RED="\033[38;5;196m"; YELLOW="\033[38;5;220m"; GRAY="\033[38;5;242m"
WHITE="\033[38;5;255m"; BG_SELECT="\033[48;5;236m"

CURSOR_HIDDEN=0
hide_cursor() { printf "\033[?25l"; CURSOR_HIDDEN=1; }
show_cursor() { [ "$CURSOR_HIDDEN" -eq 1 ] && printf "\033[?25h"; CURSOR_HIDDEN=0; }
trap 'show_cursor; echo; exit 130' INT TERM
trap 'show_cursor' EXIT

# ------------------------------------------------------------------------------
# Output helpers
# ------------------------------------------------------------------------------
log()     { printf "  %b\n" "$*"; }
ok()      { printf "  ${GREEN}+ %s${RESET}\n" "$*"; }
warn()    { printf "  ${YELLOW}! %s${RESET}\n" "$*"; }
err()     { printf "  ${RED}x %s${RESET}\n" "$*" >&2; }
section() { printf "\n  ${CYAN}${BOLD}>> %s${RESET}\n\n" "$*"; }

# Run a command, or only print it in dry-run mode.
run() {
    if [ "$DRY_RUN" -eq 1 ]; then
        printf "  ${DIM}[dry-run] %s${RESET}\n" "$*"
        return 0
    fi
    "$@"
}

# Yes/no prompt. -y skips it.
confirm() {
    [ "$ASSUME_YES" -eq 1 ] && return 0
    local ans
    printf "  ${YELLOW}%s [y/N] ${RESET}" "$1"
    IFS= read -r ans
    [[ "$ans" =~ ^[Yy]$ ]]
}

# progress_bar <current> <total> <label>
progress_bar() {
    local current=$1 total=$2 label=$3 width=32
    local filled=$(( current * width / total ))
    local empty=$(( width - filled ))
    local bar="" i
    for ((i = 0; i < filled; i++)); do bar+="#"; done
    for ((i = 0; i < empty; i++)); do bar+="-"; done
    printf "\r  ${PURPLE}[${CYAN}%s${PURPLE}]${RESET} ${BOLD}%3d%%${RESET} %-44s" \
        "$bar" $(( current * 100 / total )) "$label"
    [ "$current" -eq "$total" ] && echo
    return 0
}

new_uuid() {
    if command -v uuidgen >/dev/null 2>&1; then
        uuidgen | tr '[:upper:]' '[:lower:]'
    else
        python3 -c 'import uuid; print(uuid.uuid4())'
    fi
}

write_text() {
    local path=$1 content=$2
    if [ "$DRY_RUN" -eq 1 ]; then
        printf "  ${DIM}[dry-run] write %s -> %s${RESET}\n" "$content" "$path"
        return 0
    fi
    mkdir -p "$(dirname "$path")"
    printf '%s\n' "$content" > "$path"
}

remove_file() {
    local path=$1
    [ -e "$path" ] || [ -L "$path" ] || return 0
    run rm -f "$path"
}

# ------------------------------------------------------------------------------
# Detection
# ------------------------------------------------------------------------------
cli_path() {
    local p
    p=$(command -v agy 2>/dev/null || true)
    if [ -n "$p" ]; then printf '%s\n' "$p"; return 0; fi
    for p in "$HOME/.local/bin/agy" "$HOME/.gemini/bin/agy"; do
        if [ -x "$p" ]; then printf '%s\n' "$p"; return 0; fi
    done
    return 1
}

ide_path() {
    local p
    for p in "/Applications/$IDE_APP" "/Applications/Antigravity.app" \
             "$HOME/Applications/$IDE_APP" "$HOME/Applications/Antigravity.app"; do
        if [ -d "$p" ]; then echo "$p"; return 0; fi
    done
    return 1
}

app_candidates() {
    printf '%s\n' \
        "/Applications/$IDE_APP" \
        "/Applications/Antigravity.app" \
        "$HOME/Applications/$IDE_APP" \
        "$HOME/Applications/Antigravity.app"
}

binary_candidates() {
    printf '%s\n' \
        "$HOME/.local/bin/agy" \
        "$HOME/.local/bin/antigravity" \
        "$HOME/.local/bin/agy-ide" \
        "$HOME/.local/bin/antigravity-ide" \
        "$HOME/.gitnolo/shims/agy" \
        "/usr/local/bin/agy" \
        "/usr/local/bin/antigravity" \
        "/opt/homebrew/bin/agy" \
        "/opt/homebrew/bin/antigravity"
    local c
    for c in agy antigravity agy-ide antigravity-ide; do
        command -v "$c" 2>/dev/null || true
    done
}

data_candidates() {
    printf '%s\n' \
        "$CLI_DIR" \
        "$IDE_DIR" \
        "$GEMINI_DIR/antigravity" \
        "$GEMINI_DIR/bin" \
        "$GEMINI_DIR/logs/install.log" \
        "$GEMINI_DIR/config/projects/default-cli-project.json" \
        "$HOME/.cache/antigravity" \
        "$HOME/.antigravity" \
        "$HOME/.antigravity-ide" \
        "$HOME/.antigravity_tools" \
        "$HOME/.config/antigravity" \
        "$HOME/.local/share/antigravity" \
        "$APP_SUPPORT" \
        "$HOME/Library/Application Support/com.google.antigravity-ide.sfl4"
    local p
    for p in \
        "$HOME"/.antigravity* \
        "$HOME/.cache"/*antigravity* \
        "$HOME/.config"/*antigravity* \
        "$HOME/.local/share"/*antigravity* \
        "$GEMINI_DIR"/projects.json.*.tmp; do
        [ -e "$p" ] && printf '%s\n' "$p"
    done
}

library_matches() {
    # Globs are far faster than a deep find over all of ~/Library and cover the
    # directories that actually hold Antigravity app state.
    local p
    for p in \
        "$HOME/Library/Application Support"/*antigravity* \
        "$HOME/Library/Application Support"/*/*antigravity* \
        "$HOME/Library/Application Support/com.apple.sharedfilelist"/*/*antigravity* \
        "$HOME/Library/Caches"/*antigravity* \
        "$HOME/Library/Caches"/*/*antigravity* \
        "$HOME/Library/Preferences"/*antigravity* \
        "$HOME/Library/Preferences/ByHost"/*antigravity* \
        "$HOME/Library/Logs"/*antigravity* \
        "$HOME/Library/Logs"/*/*antigravity* \
        "$HOME/Library/Saved Application State"/*antigravity* \
        "$HOME/Library/WebKit"/*antigravity* \
        "$HOME/Library/WebKit"/*/*antigravity* \
        "$HOME/Library/HTTPStorages"/*antigravity* \
        "$HOME/Library/Cookies"/*antigravity* \
        "$HOME/Library/LaunchAgents"/*antigravity* \
        "$HOME/Library/Containers"/*antigravity* \
        "$HOME/Library/Group Containers"/*antigravity*; do
        [ -e "$p" ] && printf '%s\n' "$p"
    done
}

shell_files() {
    printf '%s\n' "${SHELL_FILES[@]}"
}

shell_line_matches() {
    local line=$1
    [[ "$line" =~ ^[[:space:]]*#[[:space:]]*Added[[:space:]]+by[[:space:]]+Antigravity ]] && return 0
    [[ "$line" =~ ^[[:space:]]*alias[[:space:]]+agy= ]] && return 0
    [[ "$line" == *".gemini/bin"* ]] && return 0
    [[ "$line" =~ ^[[:space:]]*export[[:space:]]+PATH=.*(antigravity|/agy) ]] && return 0
    return 1
}

shell_needs_clean() {
    local f=$1 line
    [ -f "$f" ] || return 1
    while IFS= read -r line || [ -n "$line" ]; do
        shell_line_matches "$line" && return 0
    done < "$f"
    return 1
}

shell_scan_lines() {
    local f=$1 line n=0
    [ -f "$f" ] || return 0
    while IFS= read -r line || [ -n "$line" ]; do
        n=$((n + 1))
        shell_line_matches "$line" && printf '%d:%s\n' "$n" "$line"
    done < "$f"
}

shell_any() {
    local f
    for f in "${SHELL_FILES[@]}"; do
        shell_needs_clean "$f" && return 0
    done
    return 1
}

# Keychain lookups are cached for the life of the process: the menu redraws on
# every keypress, and repeated `security` calls are one of the biggest delays.
KC_CACHE=""
KC_CACHE_LOADED=0

keychain_invalidate() {
    KC_CACHE=""
    KC_CACHE_LOADED=0
}

# One dump-keychain + awk call replaces three find-generic-password forks and
# avoids a slow per-line Bash parse of the dump.
keychain_load() {
    [ "$KC_CACHE_LOADED" -eq 1 ] && return 0
    KC_CACHE=$(security dump-keychain 2>/dev/null | awk '
        /^class: / {
            if (svc == "gemini" && acct == "antigravity") print svc "|" acct
            else if (svc == "Antigravity Safe Storage" || svc == "Antigravity IDE Safe Storage") print svc "|"
            svc = ""; acct = ""; next
        }
        /"svce"<blob>=/ {
            line = $0
            sub(/.*"svce"<blob>=/, "", line)
            gsub(/^"|"$/, "", line)
            svc = line
            next
        }
        /"acct"<blob>=/ {
            line = $0
            sub(/.*"acct"<blob>=/, "", line)
            gsub(/^"|"$/, "", line)
            acct = line
            next
        }
        END {
            if (svc == "gemini" && acct == "antigravity") print svc "|" acct
            else if (svc == "Antigravity Safe Storage" || svc == "Antigravity IDE Safe Storage") print svc "|"
        }
    ')
    [ -n "$KC_CACHE" ] && KC_CACHE="${KC_CACHE}"$'\n'
    KC_CACHE_LOADED=1
}

keychain_exists() {
    keychain_load
    local svc=$1 acct=$2
    case $'\n'"$KC_CACHE" in
        *$'\n'"$svc|$acct"$'\n'*) return 0 ;;
    esac
    [ -z "$acct" ] && return 1
    case $'\n'"$KC_CACHE" in
        *$'\n'"$svc|"$'\n'*) return 0 ;;
    esac
    return 1
}

keychain_any() {
    keychain_load
    [ -n "$KC_CACHE" ]
}

# Add an existing, absolute path once.
add_found_item() {
    local p=$1 existing
    [ -n "$p" ] || return 0
    case "$p" in /*) ;; *) return 0 ;; esac
    [ -e "$p" ] || [ -L "$p" ] || return 0
    for existing in "${FOUND_ITEMS[@]}"; do
        [ "$existing" = "$p" ] && return 0
    done
    FOUND_ITEMS+=("$p")
}

# Populate FOUND_ITEMS with every existing residual path.
collect_found_items() {
    FOUND_ITEMS=()
    local p
    while IFS= read -r p; do
        add_found_item "$p"
    done < <(
        app_candidates
        binary_candidates
        data_candidates
        library_matches
    )
}

# Every existing residual path, one per line.
found_items() {
    collect_found_items
    local p
    for p in "${FOUND_ITEMS[@]}"; do
        printf '%s\n' "$p"
    done
}

kind_of() {
    case "$1" in
        /Applications/*|"$HOME"/Applications/*) echo "APP" ;;
        */.gitnolo/shims/*)                     echo "SHIM" ;;
        */.local/bin/*|*/.gemini/bin/*)         echo "BINARY" ;;
        "$HOME"/Library/*)                      echo "LIBRARY" ;;
        "$HOME"/.gemini/config/projects/*|"$HOME"/.gemini/projects.json.*) echo "CONFIG" ;;
        *)                                      echo "DATA" ;;
    esac
}

size_of() {
    local s
    s=$(du -sh "$1" 2>/dev/null)
    s=${s%%$'\t'*}
    printf '%s' "${s:--}"
}

# One du call for all paths instead of one fork per path.
ITEM_SIZES=()
collect_item_sizes() {
    ITEM_SIZES=()
    [ ${#FOUND_ITEMS[@]} -eq 0 ] && return 0
    local s p
    while IFS=$'\t' read -r s p; do
        ITEM_SIZES+=("$s")
    done < <(du -sh "${FOUND_ITEMS[@]}" 2>/dev/null)
}

count_residuals() {
    collect_found_items
    local n=${#FOUND_ITEMS[@]} f entry svc acct
    for f in "${SHELL_FILES[@]}"; do
        shell_needs_clean "$f" && n=$((n + 1))
    done
    keychain_load
    for entry in "${KC_SERVICES[@]}"; do
        svc=${entry%%|*}; acct=${entry#*|}
        keychain_exists "$svc" "$acct" && n=$((n + 1))
    done
    RESIDUAL_COUNT=$n
}

# ------------------------------------------------------------------------------
# Header
# ------------------------------------------------------------------------------
draw_header() {
    # ANSI clear avoids a fork to /usr/bin/clear on every redraw.
    printf '\033[H\033[2J\033[3J'
    local cli ide count badge="" cp ip
    cp=$(cli_path || true)
    if [ -n "$cp" ]; then cli="${GREEN}+ INSTALLED${RESET} ${DIM}${cp}${RESET}"
    else cli="${GRAY}- NOT FOUND${RESET}"; fi
    ip=$(ide_path || true)
    if [ -n "$ip" ]; then ide="${GREEN}+ INSTALLED${RESET} ${DIM}${ip}${RESET}"
    else ide="${GRAY}- NOT FOUND${RESET}"; fi
    if [ -z "$RESIDUAL_COUNT" ]; then
        count_residuals
    fi
    count=$RESIDUAL_COUNT
    if [ "$count" -gt 0 ]; then count="${YELLOW}${count} item(s)${RESET}"
    else count="${GREEN}0 (clean)${RESET}"; fi
    [ "$DRY_RUN" -eq 1 ] && badge="  ${YELLOW}[DRY-RUN]${RESET}"

    printf "\n  ${BOLD}${CYAN}NOLO-APPS${RESET} ${DIM}v%s${RESET} — macOS App & Residual Manager%b\n" "$VERSION" "$badge"
    printf "  ${PURPLE}-------------------------------------------------------------${RESET}\n"
    printf "  Arch       : %s\n" "${HOSTTYPE:-$(uname -m)}"
    printf "  CLI        : %b\n" "$cli"
    printf "  IDE        : %b\n" "$ide"
    printf "  Residuals  : %b\n\n" "$count"
}

pause_return() {
    echo
    printf "  ${DIM}Press any key to return to the menu...${RESET}"
    show_cursor
    IFS= read -rsn1 _
    echo
}

# ------------------------------------------------------------------------------
# Process control
# ------------------------------------------------------------------------------
stop_antigravity() {
    section "Stopping Antigravity processes"
    run pkill -f "/Applications/Antigravity IDE.app/" 2>/dev/null
    run pkill -f "/Applications/Antigravity.app/" 2>/dev/null
    run pkill -x agy 2>/dev/null
    run pkill -x antigravity 2>/dev/null
    [ "$DRY_RUN" -eq 0 ] && sleep 0.5
    return 0
}

# ------------------------------------------------------------------------------
# Reset Antigravity machine identity
# ------------------------------------------------------------------------------
reset_machine_id() {
    section "Resetting Antigravity machine identity"

    local found=0
    [ -d "$CLI_DIR" ] && found=1
    [ -d "$IDE_DIR" ] && found=1
    [ -f "$CREDENTIAL_SCOPE" ] && found=1
    [ -f "$GEMINI_DIR/config/projects/default-cli-project.json" ] && found=1
    keychain_exists "gemini" "antigravity" && found=1

    if [ "$found" -eq 0 ]; then
        warn "No Antigravity identity data found. Nothing to reset."
        return 0
    fi

    log "${BOLD}This will rotate Antigravity's identity and sign you out:${RESET}"
    printf "    ${YELLOW}%-9s${RESET} %s\n" "CLI ID"    "$CLI_DIR/installation_id"
    printf "    ${YELLOW}%-9s${RESET} %s\n" "CLI UUID"  "$CLI_DIR/jetski_state.pbtxt (installation_uuid + onboarding)"
    printf "    ${YELLOW}%-9s${RESET} %s\n" "IDE ID"    "$IDE_DIR/installation_id"
    printf "    ${YELLOW}%-9s${RESET} %s\n" "ONBOARD"  "$CLI_DIR/cache/onboarding.json"
    printf "    ${YELLOW}%-9s${RESET} %s\n" "PROJECT"  "$CLI_DIR/cache/default_project_id.txt"
    printf "    ${YELLOW}%-9s${RESET} %s\n" "PROJECT"  "$GEMINI_DIR/config/projects/default-cli-project.json"
    printf "    ${YELLOW}%-9s${RESET} %s\n" "AUTH"     "$CLI_DIR/antigravity-oauth-token (if present)"
    printf "    ${YELLOW}%-9s${RESET} %s\n" "AUTH"     "keychain: gemini / antigravity"
    printf "    ${YELLOW}%-9s${RESET} %s\n" "SCOPE"    "$CREDENTIAL_SCOPE"
    printf "    ${YELLOW}%-9s${RESET} %s\n" "UPDATER"  "any Antigravity .updaterId files"
    echo
    log "${DIM}Safe Storage keychain items are left intact here; Deep Uninstall removes them.${RESET}"
    echo

    confirm "Rotate Antigravity identity now?" || { warn "Cancelled. Nothing was changed."; return 1; }

    stop_antigravity

    local new_cli_id new_cli_uuid new_ide
    new_cli_id=$(new_uuid)
    new_cli_uuid=$(new_uuid)
    new_ide=$(new_uuid)

    section "Rotating CLI identity"
    if [ -d "$CLI_DIR" ]; then
        write_text "$CLI_DIR/installation_id" "$new_cli_id"
        ok "CLI installation_id rotated."

        if [ -f "$CLI_DIR/jetski_state.pbtxt" ]; then
            if [ "$DRY_RUN" -eq 1 ]; then
                printf "  ${DIM}[dry-run] rotate installation_uuid and remove post_onboarding in %s${RESET}\n" "$CLI_DIR/jetski_state.pbtxt"
            else
                local tmp
                tmp=$(mktemp -t nolo-jetski) || return 1
                awk -v uuid="$new_cli_uuid" '
                    BEGIN { skip = 0; depth = 0; found = 0 }
                    /^[[:space:]]*post_onboarding:[[:space:]]*\{/ {
                        line = $0
                        opens = gsub(/\{/, "{", line)
                        closes = gsub(/\}/, "}", line)
                        depth = opens - closes
                        skip = (depth > 0) ? 1 : 0
                        next
                    }
                    skip {
                        opens = gsub(/\{/, "{")
                        closes = gsub(/\}/, "}")
                        depth += opens - closes
                        if (depth <= 0) skip = 0
                        next
                    }
                    /installation_uuid:/ {
                        sub(/installation_uuid:[[:space:]]*"[^"]*"/, "installation_uuid:  \"" uuid "\"")
                        sub(/installation_uuid:[[:space:]]*[^"[:space:]]+/, "installation_uuid:  \"" uuid "\"")
                        found = 1
                        print
                        next
                    }
                    { print }
                    END {
                        if (!found) print "installation_uuid:  \"" uuid "\""
                    }
                ' "$CLI_DIR/jetski_state.pbtxt" > "$tmp"
                if [ $? -eq 0 ]; then
                    cat "$tmp" > "$CLI_DIR/jetski_state.pbtxt"
                    ok "installation_uuid rotated and cached onboarding cleared."
                else
                    warn "Could not rewrite jetski_state.pbtxt; leaving it unchanged."
                fi
                rm -f "$tmp"
            fi
        else
            warn "jetski_state.pbtxt not found; skipping installation_uuid."
        fi

        remove_file "$CLI_DIR/cache/onboarding.json"
        remove_file "$CLI_DIR/cache/default_project_id.txt"
        remove_file "$CLI_DIR/antigravity-oauth-token"
        ok "Onboarding, default project and OAuth token cleared."
    else
        warn "CLI data directory not found; skipping CLI files."
    fi

    section "Rotating IDE identity"
    if [ -d "$IDE_DIR" ]; then
        write_text "$IDE_DIR/installation_id" "$new_ide"
        ok "IDE installation_id rotated."
    else
        warn "IDE data directory not found; skipping IDE files."
    fi

    section "Clearing shared identity bindings"
    remove_file "$GEMINI_DIR/config/projects/default-cli-project.json"
    remove_file "$CREDENTIAL_SCOPE"
    ok "Default project binding and credential-user-scope cleared."

    local updater
    while IFS= read -r updater; do
        [ -n "$updater" ] || continue
        write_text "$updater" "$(new_uuid)"
        ok "Rotated $(basename "$updater") in $(dirname "$updater")."
    done < <(find "$CLI_DIR" "$IDE_DIR" "$APP_SUPPORT" -name '.updaterId' -type f 2>/dev/null || true)

    section "Removing Antigravity auth credential"
    if keychain_exists "gemini" "antigravity"; then
        if run security delete-generic-password -s "gemini" -a "antigravity"; then
            ok "Keychain item gemini / antigravity removed."
        else
            warn "Could not delete keychain item gemini / antigravity."
        fi
    else
        log "${DIM}No gemini / antigravity keychain item found.${RESET}"
    fi
    keychain_invalidate

    if [ "$DRY_RUN" -eq 1 ]; then
        ok "Dry run complete. No changes made."
        return 0
    fi

    echo
    printf "  ${CYAN}New Antigravity identity:${RESET}\n"
    if [ -d "$CLI_DIR" ]; then
        printf "  CLI installation_id   : ${GREEN}%s${RESET}\n" "$new_cli_id"
        printf "  CLI installation_uuid : ${GREEN}%s${RESET}\n" "$new_cli_uuid"
    fi
    if [ -d "$IDE_DIR" ]; then
        printf "  IDE installation_id   : ${GREEN}%s${RESET}\n" "$new_ide"
    fi
    echo
    log "${DIM}Sign in again with the account you want to use. Server-side quotas can still apply; this only changes local identity.${RESET}"
    return 0
}

# ------------------------------------------------------------------------------
# Install actions
# ------------------------------------------------------------------------------
install_cli() {
    section "Installing Antigravity CLI"
    if [ "$DRY_RUN" -eq 1 ]; then
        log "${DIM}[dry-run] download $CLI_URL, then run it${RESET}"
        return 0
    fi
    # Download first, then execute: a failed download never runs partial code.
    local tmp
    tmp=$(mktemp -t nolo-agy) || return 1
    if ! curl -fsSL "$CLI_URL" -o "$tmp"; then
        err "Could not download the CLI installer."
        rm -f "$tmp"; return 1
    fi
    bash "$tmp"; local rc=$?
    rm -f "$tmp"
    if [ "$rc" -eq 0 ]; then ok "Antigravity CLI installed."; else err "CLI installer exited with $rc."; return 1; fi
}

install_ide() {
    section "Installing Antigravity IDE (Intel x64)"
    if [ "$(uname -m)" = "arm64" ]; then
        warn "Intel build on Apple Silicon: runs under Rosetta 2 (softwareupdate --install-rosetta --agree-to-license)."
    fi
    if ide_path >/dev/null 2>&1; then
        confirm "Antigravity IDE is already installed. Replace it?" || { warn "Skipped."; return 1; }
    fi
    if [ "$DRY_RUN" -eq 1 ]; then
        log "${DIM}[dry-run] download DMG -> mount -> copy '$IDE_APP' to /Applications -> strip quarantine -> detach${RESET}"
        return 0
    fi

    sudo -v || { err "sudo authentication failed."; return 1; }

    local dir dmg mnt src rc=0
    dir=$(mktemp -d -t nolo-apps) || return 1
    dmg="$dir/antigravity.dmg"
    mnt="$dir/mnt"
    src="$mnt/$IDE_APP"
    mkdir "$mnt"

    log "${DIM}Source: Google Edge DL (v2.5.5)${RESET}"
    if ! curl -# -fL -o "$dmg" "$DMG_URL"; then
        err "Download failed."; rm -rf "$dir"; return 1
    fi

    progress_bar 1 4 "Mounting disk image..."
    if ! hdiutil attach "$dmg" -mountpoint "$mnt" -nobrowse -readonly -quiet; then
        err "Could not mount the disk image."; rm -rf "$dir"; return 1
    fi

    if [ ! -d "$src" ]; then
        err "'$IDE_APP' not found inside the disk image."
        hdiutil detach "$mnt" -quiet; rm -rf "$dir"; return 1
    fi

    progress_bar 2 4 "Copying to /Applications..."
    sudo rm -rf "/Applications/$IDE_APP" && sudo cp -R "$src" /Applications/ || rc=1

    progress_bar 3 4 "Clearing Gatekeeper quarantine..."
    [ "$rc" -eq 0 ] && sudo xattr -dr com.apple.quarantine "/Applications/$IDE_APP" 2>/dev/null

    progress_bar 4 4 "Detaching and cleaning up..."
    hdiutil detach "$mnt" -quiet 2>/dev/null
    rm -rf "$dir"

    if [ "$rc" -eq 0 ]; then ok "Antigravity IDE installed to /Applications."; else err "Copy failed."; return 1; fi
}

# ------------------------------------------------------------------------------
# Shell cleanup
# ------------------------------------------------------------------------------
clean_shell_files() {
    local f tmp backup
    for f in "${SHELL_FILES[@]}"; do
        [ -f "$f" ] || continue
        shell_needs_clean "$f" || continue

        if [ "$DRY_RUN" -eq 1 ]; then
            printf "  ${DIM}[dry-run] clean %s${RESET}\n" "$f"
            shell_scan_lines "$f" | while IFS= read -r line; do
                printf "    ${DIM}%s${RESET}\n" "$line"
            done
            continue
        fi

        backup="$f.nolo-bak"
        [ -e "$backup" ] && backup="$f.nolo-bak.$(date +%Y%m%d_%H%M%S)"
        cp "$f" "$backup" || { warn "Could not back up $f."; continue; }
        tmp=$(mktemp -t nolo-shell) || continue
        awk '
            BEGIN { pending = 0 }
            /^[[:space:]]*# Added by Antigravity( IDE| CLI installer)?[[:space:]]*$/ {
                pending = 1
                next
            }
            {
                if (pending) {
                    if ($0 ~ /^[[:space:]]*$/) next
                    if ($0 ~ /^[[:space:]]*export[[:space:]]+PATH=.*(\.local\/bin|\.gemini\/bin|antigravity|\/agy)/) {
                        pending = 0
                        next
                    }
                    pending = 0
                }
                if ($0 ~ /^[[:space:]]*alias[[:space:]]+agy=/) next
                if ($0 ~ /\.gemini\/bin/) next
                if ($0 ~ /^[[:space:]]*export[[:space:]]+PATH=.*(antigravity|\/agy)/) next
                print
            }
        ' "$f" > "$tmp"
        if [ $? -eq 0 ]; then
            cat "$tmp" > "$f"
            ok "Cleaned $f (backup: $backup)."
        else
            warn "Could not clean $f; leaving it unchanged."
        fi
        rm -f "$tmp"
    done
}

# ------------------------------------------------------------------------------
# Uninstall
# ------------------------------------------------------------------------------
uninstall_all() {
    section "Deep uninstall: Antigravity IDE, CLI, identity and residuals"

    local items total i=0 left left_shell=0 left_kc=0 left_cmd=0 lingering_agy="" lingering_ant=""
    local found_count=0 p idx=0 f entry svc acct
    collect_found_items
    found_count=${#FOUND_ITEMS[@]}
    if [ "$found_count" -gt 0 ]; then
        items=$(printf '%s\n' "${FOUND_ITEMS[@]}")
    fi

    if [ -z "$items" ] && ! shell_any && ! keychain_any; then
        ok "Nothing to remove."
        return 0
    fi

    log "${BOLD}The following will be removed:${RESET}"
    if [ "$found_count" -gt 0 ]; then
        collect_item_sizes
        for p in "${FOUND_ITEMS[@]}"; do
            printf "    ${YELLOW}%-9s${RESET} %s ${DIM}(%s)${RESET}\n" \
                "$(kind_of "$p")" "$p" "${ITEM_SIZES[$idx]:--}"
            idx=$((idx + 1))
        done
    fi
    if [ -f "$CLI_DIR/installation_id" ] || [ -f "$IDE_DIR/installation_id" ] || [ -f "$CREDENTIAL_SCOPE" ]; then
        printf "    ${YELLOW}%-9s${RESET} Antigravity installation IDs, onboarding cache, auth token\n" "IDENTITY"
    fi
    for f in "${SHELL_FILES[@]}"; do
        shell_needs_clean "$f" && printf "    ${YELLOW}%-9s${RESET} %s (Antigravity blocks; backup kept)\n" "SHELL" "$f"
    done
    for entry in "${KC_SERVICES[@]}"; do
        svc=${entry%%|*}; acct=${entry#*|}
        if keychain_exists "$svc" "$acct"; then
            if [ -n "$acct" ]; then
                printf "    ${YELLOW}%-9s${RESET} %s / %s\n" "KEYCHAIN" "$svc" "$acct"
            else
                printf "    ${YELLOW}%-9s${RESET} %s\n" "KEYCHAIN" "$svc"
            fi
        fi
    done
    echo

    confirm "Proceed with deep uninstall?" || { warn "Cancelled. Nothing was removed."; return 1; }

    local app_items
    app_items=$(printf '%s\n' "$items" | grep '^/Applications/' || true)
    if [ -n "$app_items" ] && [ "$DRY_RUN" -eq 0 ]; then
        sudo -v || { err "sudo authentication failed."; return 1; }
    fi

    stop_antigravity

    total=$(printf '%s\n' "$items" | grep -c . || true)
    if [ "$total" -gt 0 ]; then
        section "Removing files"
        while IFS= read -r p; do
            [ -z "$p" ] && continue
            i=$((i + 1))
            progress_bar "$i" "$total" "Removing $(basename "$p")"
            case "$p" in
                /Applications/*) run sudo rm -rf "$p" ;;
                *)               run rm -rf "$p" ;;
            esac
        done <<< "$items"
    fi

    section "Cleaning shell startup files"
    if shell_any; then
        clean_shell_files
    else
        ok "No Antigravity shell blocks found."
    fi

    section "Removing keychain items"
    local kc_found=0
    for entry in "${KC_SERVICES[@]}"; do
        svc=${entry%%|*}; acct=${entry#*|}
        if keychain_exists "$svc" "$acct"; then
            kc_found=1
            if [ "$svc" = "gemini" ]; then
                run security delete-generic-password -s "$svc" -a "$acct" \
                    || warn "Could not delete keychain item $svc / $acct."
            else
                run security delete-generic-password -s "$svc" \
                    || warn "Could not delete keychain service $svc."
            fi
        fi
    done
    keychain_invalidate
    [ "$kc_found" -eq 0 ] && ok "No Antigravity keychain items found."

    if [ "$DRY_RUN" -eq 1 ]; then
        ok "Dry run complete. No changes made."
        return 0
    fi

    section "Verifying"
    left=$(found_items)
    shell_any && left_shell=1
    keychain_any && left_kc=1
    lingering_agy=$(command -v agy 2>/dev/null || true)
    lingering_ant=$(command -v antigravity 2>/dev/null || true)
    [ -n "$lingering_agy" ] && left_cmd=1
    [ -n "$lingering_ant" ] && left_cmd=1

    if [ -z "$left" ] && [ "$left_shell" -eq 0 ] && [ "$left_kc" -eq 0 ] && [ "$left_cmd" -eq 0 ]; then
        ok "Deep uninstall finished. No Antigravity files, keychain items or shell blocks remain."
    else
        [ -n "$left" ] && warn "Residual paths remain:"
        if [ -n "$left" ]; then
            printf '%s\n' "$left" | while IFS= read -r p; do
                [ -n "$p" ] && printf "    ${YELLOW}%s${RESET}\n" "$p"
            done
        fi
        [ "$left_shell" -eq 1 ] && warn "Some Antigravity shell blocks remain in your startup files."
        [ "$left_kc" -eq 1 ] && warn "Some Antigravity keychain items remain."
        [ -n "$lingering_agy" ] && warn "agy still resolves to $lingering_agy."
        [ -n "$lingering_ant" ] && warn "antigravity still resolves to $lingering_ant."
        return 1
    fi

    # Generic ~/.local/bin PATH lines are intentionally kept: other tools use them.
    local line
    for f in "${SHELL_FILES[@]}"; do
        [ -f "$f" ] || continue
        while IFS= read -r line || [ -n "$line" ]; do
            if [[ "$line" =~ ^[[:space:]]*export[[:space:]]+PATH=.*\.local/bin ]]; then
                warn "Kept generic ~/.local/bin PATH line in $f (shared by other tools)."
                break
            fi
        done < "$f"
    done
    return 0
}

# ------------------------------------------------------------------------------
# Scan
# ------------------------------------------------------------------------------
show_identity() {
    local v line onboard
    if [ -f "$CLI_DIR/installation_id" ]; then
        v=$(<"$CLI_DIR/installation_id")
        printf "  ${YELLOW}%-9s${RESET} CLI installation_id   : %s\n" "IDENTITY" "$v"
    fi
    if [ -f "$CLI_DIR/jetski_state.pbtxt" ]; then
        v=""; onboard=0
        while IFS= read -r line || [ -n "$line" ]; do
            if [ -z "$v" ] && [[ "$line" =~ installation_uuid:[[:space:]]*\"([^\"]+)\" ]]; then
                v="${BASH_REMATCH[1]}"
            fi
            [[ "$line" == *post_onboarding* ]] && onboard=1
        done < "$CLI_DIR/jetski_state.pbtxt"
        [ -n "$v" ] && printf "  ${YELLOW}%-9s${RESET} CLI installation_uuid : %s\n" "IDENTITY" "$v"
        [ "$onboard" -eq 1 ] && printf "  ${YELLOW}%-9s${RESET} Onboarding            : completed (cached)\n" "IDENTITY"
    fi
    if [ -f "$IDE_DIR/installation_id" ]; then
        v=$(<"$IDE_DIR/installation_id")
        printf "  ${YELLOW}%-9s${RESET} IDE installation_id   : %s\n" "IDENTITY" "$v"
    fi
    if [ -f "$CLI_DIR/cache/onboarding.json" ]; then
        printf "  ${YELLOW}%-9s${RESET} Onboarding cache      : %s\n" "IDENTITY" "$CLI_DIR/cache/onboarding.json"
    fi
    if [ -f "$CLI_DIR/cache/default_project_id.txt" ]; then
        v=$(<"$CLI_DIR/cache/default_project_id.txt")
        printf "  ${YELLOW}%-9s${RESET} Default project       : %s\n" "IDENTITY" "$v"
    fi
    if [ -f "$CREDENTIAL_SCOPE" ]; then
        v=$(<"$CREDENTIAL_SCOPE")
        printf "  ${YELLOW}%-9s${RESET} Credential user scope : %s\n" "IDENTITY" "$v"
    fi
    if [ -f "$CLI_DIR/antigravity-oauth-token" ]; then
        printf "  ${YELLOW}%-9s${RESET} OAuth token file      : %s\n" "IDENTITY" "$CLI_DIR/antigravity-oauth-token"
    fi
}

scan_residuals() {
    section "Scanning for Antigravity files and residuals"
    collect_found_items
    collect_item_sizes
    local found=0 p f entry svc acct i=0
    for p in "${FOUND_ITEMS[@]}"; do
        printf "  ${YELLOW}%-9s${RESET} %s ${DIM}(%s)${RESET}\n" \
            "$(kind_of "$p")" "$p" "${ITEM_SIZES[$i]:--}"
        i=$((i + 1))
        found=$((found + 1))
    done

    section "Identity and quota state"
    show_identity
    if [ ! -f "$CLI_DIR/installation_id" ] && [ ! -f "$IDE_DIR/installation_id" ] && [ ! -f "$CREDENTIAL_SCOPE" ]; then
        ok "No Antigravity identity files found."
    fi

    section "Shell startup files"
    local shell_found=0
    for f in "${SHELL_FILES[@]}"; do
        if shell_needs_clean "$f"; then
            shell_found=1
            printf "  ${YELLOW}%-9s${RESET} %s\n" "SHELL" "$f"
            shell_scan_lines "$f" | while IFS= read -r line; do
                printf "              ${DIM}%s${RESET}\n" "$line"
            done
            found=$((found + 1))
        fi
    done
    [ "$shell_found" -eq 0 ] && ok "No Antigravity shell blocks found."

    section "Keychain items"
    local kc_found=0
    for entry in "${KC_SERVICES[@]}"; do
        svc=${entry%%|*}; acct=${entry#*|}
        if keychain_exists "$svc" "$acct"; then
            kc_found=1
            if [ -n "$acct" ]; then
                printf "  ${YELLOW}%-9s${RESET} %s / %s\n" "KEYCHAIN" "$svc" "$acct"
            else
                printf "  ${YELLOW}%-9s${RESET} %s\n" "KEYCHAIN" "$svc"
            fi
            found=$((found + 1))
        fi
    done
    [ "$kc_found" -eq 0 ] && ok "No Antigravity keychain items found."

    section "PATH resolution"
    cp=$(command -v agy 2>/dev/null || true)
    if [ -n "$cp" ]; then
        printf "  ${YELLOW}%-9s${RESET} agy -> %s\n" "PATH" "$cp"
    else
        printf "  ${GREEN}%-9s${RESET} agy -> not found\n" "PATH"
    fi
    cp=$(command -v antigravity 2>/dev/null || true)
    if [ -n "$cp" ]; then
        printf "  ${YELLOW}%-9s${RESET} antigravity -> %s\n" "PATH" "$cp"
    else
        printf "  ${GREEN}%-9s${RESET} antigravity -> not found\n" "PATH"
    fi

    echo
    if [ "$found" -eq 0 ]; then
        ok "Your Mac is clean. No Antigravity files, identity or residuals found."
    else
        log "${DIM}$found item(s) found. Use 'Deep Uninstall' to remove them.${RESET}"
        log "${DIM}Use 'Reset Machine ID' to rotate identity without uninstalling.${RESET}"
    fi
}

# ------------------------------------------------------------------------------
# Dispatch
# ------------------------------------------------------------------------------
dispatch() {
    case "$1" in
        all)       install_cli || return 1; echo; install_ide ;;
        cli)       install_cli ;;
        ide)       install_ide ;;
        fresh)     reset_machine_id || return 1; echo; install_cli || return 1; echo; install_ide ;;
        reset)     reset_machine_id ;;
        uninstall) uninstall_all ;;
        scan)      scan_residuals ;;
    esac
}

usage() {
    cat << EOF
nolo-apps v$VERSION: Antigravity install / identity reset / uninstall manager

Usage: nolo-apps [options] [action]

Actions (omit for interactive menu):
  --install-all         Install CLI and IDE
  --install-cli         Install CLI only
  --install-ide         Install IDE only
  --fresh               Reset Antigravity identity, then install CLI + IDE
  --reset-machine-id    Rotate Antigravity installation IDs and clear auth
                        (alias: --reset)
  --uninstall           Deep uninstall: IDE, CLI, identity, keychain, shells
                        (alias: --purge)
  --scan                Scan for residuals, no changes

Options:
  --dry-run             Print what would run, change nothing
  -y, --yes             Skip confirmation prompts
  -h, --help            Show this help
  --version             Show version
EOF
}

# ------------------------------------------------------------------------------
# Interactive menu
# ------------------------------------------------------------------------------
OPTIONS=(
    "  Install Everything      CLI + Intel IDE"
    "  Install CLI Only        official install script"
    "  Install IDE Only        Intel DMG"
    "  Reset Machine ID        rotate Antigravity identity"
    "  Deep Uninstall All      IDE + CLI + identity + shells"
    "  Scan Residuals          read-only"
    "  Exit"
)
ACTIONS=(all cli ide reset uninstall scan exit)

execute_selected() {
    show_cursor
    draw_header
    case "$1" in
        6) echo; ok "Exited nolo-apps."; exit 0 ;;
        *)
            dispatch "${ACTIONS[$1]}"
            RESIDUAL_COUNT=""
            keychain_invalidate
            pause_return
            ;;
    esac
}

menu_loop() {
    local selected=0 key rest n=${#OPTIONS[@]} i num
    while true; do
        hide_cursor
        draw_header
        printf "  ${DIM}up/down or 1-7 to select  enter to run  d to toggle dry-run  q to quit${RESET}\n\n"
        for i in "${!OPTIONS[@]}"; do
            num=$((i + 1))
            if [ "$i" -eq "$selected" ]; then
                printf "  ${BG_SELECT}${CYAN} > [%s]${BOLD}${WHITE}%s ${RESET}\n" "$num" "${OPTIONS[$i]}"
            else
                printf "     ${GRAY}[%s]${RESET}%s\n" "$num" "${OPTIONS[$i]}"
            fi
        done

        IFS= read -rsn1 key
        if [[ "$key" == $'\x1b' ]]; then
            IFS= read -rsn2 rest
            case "$rest" in
                "[A") selected=$(( (selected - 1 + n) % n )) ;;
                "[B") selected=$(( (selected + 1) % n )) ;;
            esac
            continue
        fi

        case "$key" in
            [1-7]) execute_selected $(( key - 1 )) ;;
            "")    execute_selected "$selected" ;;
            d|D)   DRY_RUN=$(( 1 - DRY_RUN )) ;;
            q|Q)   show_cursor; echo; ok "Goodbye!"; exit 0 ;;
        esac
    done
}

# ------------------------------------------------------------------------------
# Entry point
# ------------------------------------------------------------------------------
ACTION=""
while [ $# -gt 0 ]; do
    case "$1" in
        --dry-run)                     DRY_RUN=1 ;;
        -y|--yes)                      ASSUME_YES=1 ;;
        --install-all)                 ACTION=all ;;
        --install-cli)                 ACTION=cli ;;
        --install-ide)                 ACTION=ide ;;
        --fresh)                       ACTION=fresh ;;
        --reset-machine-id|--reset)    ACTION=reset ;;
        --uninstall|--purge)           ACTION=uninstall ;;
        --scan)                        ACTION=scan ;;
        -h|--help)                     usage; exit 0 ;;
        --version)                     echo "$VERSION"; exit 0 ;;
        *)                             err "Unknown option: $1"; usage; exit 2 ;;
    esac
    shift
done

if [ -n "$ACTION" ]; then
    dispatch "$ACTION"
    exit $?
fi

menu_loop
