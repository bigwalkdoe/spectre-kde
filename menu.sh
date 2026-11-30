#!/usr/bin/env bash
# spectre-desktop -- menu.sh
# Interactive menu for spectre-desktop management

set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"

# Colors
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
BOLD='\033[1m'
NC='\033[0m'

show_header() {
    clear
    echo -e "${BOLD}${CYAN}╔══════════════════════════════════════════════════════════════╗${NC}"
    echo -e "${BOLD}${CYAN}║                    SPECTRE-DESKTOP MANAGER                       ║${NC}"
    echo -e "${BOLD}${CYAN}║        macOS-inspired KDE Plasma Configuration               ║${NC}"
    echo -e "${BOLD}${CYAN}╚══════════════════════════════════════════════════════════════╝${NC}"
    echo ""
}

show_status() {
    echo -e "${BOLD}Quick Status:${NC}"
    # The Global Theme is authoritative (same as toggle-theme.sh and
    # verify.sh). Marker files only record the last verified apply, so they
    # are a fallback for when kdeglobals is unavailable.
    local lnf_pkg
    lnf_pkg="$(kreadconfig6 --file "$HOME/.config/kdeglobals" --group KDE --key LookAndFeelPackage 2>/dev/null || true)"
    case "$lnf_pkg" in
        *Orchis-dark)
            echo -e "  Theme: ${BLUE}Dark (Orchis-dark)${NC}"
            ;;
        *Orchis)
            echo -e "  Theme: ${YELLOW}Light (Orchis)${NC}"
            ;;
        "")
            if [ -f "$ROOT/.applied-dark" ]; then
                echo -e "  Theme: ${BLUE}Dark (Orchis-dark, from marker)${NC}"
            elif [ -f "$ROOT/.applied-light" ]; then
                echo -e "  Theme: ${YELLOW}Light (Orchis, from marker)${NC}"
            else
                echo -e "  Theme: ${RED}Not applied or unknown${NC}"
            fi
            ;;
        *)
            echo -e "  Theme: ${RED}Unknown ($lnf_pkg)${NC}"
            ;;
    esac
    local backup_count
    backup_count=$(find "$HOME/.config/kde-backups" -mindepth 1 -maxdepth 1 -type d 2>/dev/null | wc -l || true)
    echo -e "  Backups: $backup_count available"
    echo ""
}

show_menu() {
    echo -e "${BOLD}MAIN MENU${NC}"
    echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
    echo ""
    echo -e "${GREEN}1)${NC} Apply Configuration"
    echo -e "${GREEN}2)${NC} Toggle Theme (Light/Dark)"
    echo -e "${GREEN}3)${NC} Status Overview"
    echo -e "${GREEN}4)${NC} Doctor (Diagnose Issues)"
    echo -e "${GREEN}5)${NC} Verify Configuration"
    echo -e "${GREEN}6)${NC} Preflight Check (Validate Before Apply)"
    echo ""
    echo -e "${CYAN}CUSTOMIZATION${NC}"
    echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
    echo ""
    echo -e "${GREEN}7)${NC} Manage Dock Applications"
    echo -e "${GREEN}8)${NC} Manage Wallpapers"
    echo -e "${GREEN}9)${NC} Per-Monitor Wallpapers"
    echo -e "${GREEN}10)${NC} Manage Autostart Apps"
    echo -e "${GREEN}11)${NC} Configure Dock Settings"
    echo -e "${GREEN}12)${NC} Configure Top Bar Settings"
    echo -e "${GREEN}13)${NC} Manage KWin Window Rules"
    echo -e "${GREEN}14)${NC} Manage Night Color (Blue Light Filter)"
    echo -e "${GREEN}15)${NC} Manage Fonts"
    echo -e "${GREEN}16)${NC} Manage Notifications"
    echo -e "${GREEN}17)${NC} Quick Update (Dock/Panels/Tray)"
    echo ""
    echo -e "${YELLOW}MAINTENANCE${NC}"
    echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
    echo ""
    echo -e "${GREEN}18)${NC} Create Backup"
    echo -e "${GREEN}19)${NC} Rollback to Previous Backup"
    echo -e "${GREEN}20)${NC} Sync Current Config to Repo"
    echo -e "${GREEN}21)${NC} Detect Environment"
    echo -e "${GREEN}22)${NC} Export Current Config as Profile"
    echo -e "${GREEN}23)${NC} Import Configuration Profile"
    echo -e "${GREEN}24)${NC} Install Dependencies"
    echo -e "${GREEN}25)${NC} Reset/Restore Options"
    echo -e "${GREEN}26)${NC} Manage System Tray (Pinned Items)"
    echo -e "${GREEN}27)${NC} Manage Top Bar Widgets"
    echo -e "${GREEN}28)${NC} Manage Splash Screen"
    echo -e "${GREEN}29)${NC} Manage SDDM Login Screen"
    echo -e "${GREEN}30)${NC} Manage GTK Theme"
    echo -e "${GREEN}31)${NC} Manage Power Settings"
    echo -e "${GREEN}32)${NC} Clean Old Backups"
    echo -e "${GREEN}33)${NC} Manage Cursor Theme"
    echo -e "${GREEN}34)${NC} Manage Icon Theme"
    echo ""
    echo -e "${RED}0)${NC} Exit"
    echo ""
    echo -n "Enter your choice [0-34]: "
}

apply_menu() {
    echo ""
    echo -e "${BOLD}Apply Configuration${NC}"
    echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
    echo ""
    echo -e "${GREEN}1)${NC} Apply Light Theme (Orchis)"
    echo -e "${GREEN}2)${NC} Apply Dark Theme (Orchis-dark)"
    echo -e "${CYAN}3)${NC} Apply Light Theme (Quick Mode)"
    echo -e "${CYAN}4)${NC} Apply Dark Theme (Quick Mode)"
    echo -e "${RED}0)${NC} Back to Main Menu"
    echo ""
    echo -n "Enter your choice [0-4]: "
    read -r choice
    case $choice in
        1)
            echo ""
            echo -e "${YELLOW}Applying light theme...${NC}"
            cd "$ROOT" && ./apply.sh --light
            echo ""
            read -p "Press Enter to continue..."
            ;;
        2)
            echo ""
            echo -e "${YELLOW}Applying dark theme...${NC}"
            cd "$ROOT" && ./apply.sh --dark
            echo ""
            read -p "Press Enter to continue..."
            ;;
        3)
            echo ""
            echo -e "${YELLOW}Applying light theme (quick)...${NC}"
            cd "$ROOT" && ./apply.sh --light --quick
            echo ""
            read -p "Press Enter to continue..."
            ;;
        4)
            echo ""
            echo -e "${YELLOW}Applying dark theme (quick)...${NC}"
            cd "$ROOT" && ./apply.sh --dark --quick
            echo ""
            read -p "Press Enter to continue..."
            ;;
        0)
            return
            ;;
        *)
            echo -e "${RED}Invalid choice${NC}"
            sleep 1
            ;;
    esac
}

dock_menu() {
    while true; do
        show_header
        show_status
        echo -e "${BOLD}DOCK MANAGEMENT${NC}"
        echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
        echo ""
        echo -e "${GREEN}1)${NC} List Pinned Apps"
        echo -e "${GREEN}2)${NC} Find/ Search Apps"
        echo -e "${GREEN}3)${NC} Add App to Dock"
        echo -e "${GREEN}4)${NC} Remove App from Dock"
        echo -e "${GREEN}5)${NC} View Dock Configuration"
        echo -e "${GREEN}6)${NC} Set Dock Config Key (e.g. DOCK_CENTERED, DOCK_FIT_TO_CONTENT)"
        echo -e "${GREEN}7)${NC} Enforce Dock View Settings (normalize screen groups)"
        echo -e "${RED}0)${NC} Back to Main Menu"
        echo ""
        echo -n "Enter your choice [0-7]: "
        read -r choice
        case $choice in
            1)
                echo ""
                "$ROOT/scripts/manage-dock.sh" list
                echo ""
                read -p "Press Enter to continue..."
                ;;
            2)
                echo ""
                echo -n "Enter search term: "
                read -r term
                echo ""
                "$ROOT/scripts/manage-dock.sh" find "$term"
                echo ""
                read -p "Press Enter to continue..."
                ;;
            3)
                echo ""
                echo -n "Enter app ID or .desktop filename: "
                read -r app
                echo ""
                "$ROOT/scripts/manage-dock.sh" add "$app"
                echo ""
                read -p "Press Enter to continue..."
                ;;
            4)
                echo ""
                echo -n "Enter app ID to remove: "
                read -r app
                echo ""
                "$ROOT/scripts/manage-dock.sh" remove "$app"
                echo ""
                read -p "Press Enter to continue..."
                ;;
            5)
                echo ""
                "$ROOT/scripts/manage-dock.sh" config
                echo ""
                read -p "Press Enter to continue..."
                ;;
            6)
                echo ""
                echo -n "Dock config key (e.g. DOCK_CENTERED): "
                read -r dkey
                echo -n "Value (e.g. true/false): "
                read -r dval
                echo ""
                if [ -n "$dkey" ] && [ -n "$dval" ]; then
                    "$ROOT/scripts/manage-dock.sh" set "$dkey" "$dval"
                else
                    echo -e "${RED}Key and value are required${NC}"
                fi
                echo ""
                read -p "Press Enter to continue..."
                ;;
            7)
                echo ""
                if [ -x "$ROOT/scripts/enforce-dock-view-settings.sh" ]; then
                    "$ROOT/scripts/enforce-dock-view-settings.sh" || true
                else
                    echo -e "${RED}enforce-dock-view-settings.sh not found${NC}"
                fi
                echo ""
                read -p "Press Enter to continue..."
                ;;
            0)
                break
                ;;
            *)
                echo -e "${RED}Invalid choice${NC}"
                sleep 1
                ;;
        esac
    done
}

tray_menu() {
    while true; do
        show_header
        show_status
        echo -e "${BOLD}SYSTEM TRAY MANAGEMENT${NC}"
        echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
        echo ""
        echo -e "${GREEN}1)${NC} List Pinned Tray Items"
        echo -e "${GREEN}2)${NC} Pin a Tray Item"
        echo -e "${GREEN}3)${NC} Unpin a Tray Item"
        echo -e "${GREEN}4)${NC} Reset to Defaults"
        echo -e "${GREEN}5)${NC} Status"
        echo -e "${RED}0)${NC} Back to Main Menu"
        echo ""
        echo -n "Enter your choice [0-5]: "
        read -r choice
        case $choice in
            1)
                echo ""
                "$ROOT/scripts/manage-tray.sh" list
                echo ""
                read -p "Press Enter to continue..."
                ;;
            2)
                echo ""
                echo -n "Enter item id (e.g. clipboard, battery): "
                read -r item
                echo ""
                "$ROOT/scripts/manage-tray.sh" pin "$item"
                echo ""
                read -p "Press Enter to continue..."
                ;;
            3)
                echo ""
                echo -n "Enter item id to unpin: "
                read -r item
                echo ""
                "$ROOT/scripts/manage-tray.sh" unpin "$item"
                echo ""
                read -p "Press Enter to continue..."
                ;;
            4)
                echo ""
                "$ROOT/scripts/manage-tray.sh" reset
                echo ""
                read -p "Press Enter to continue..."
                ;;
            5)
                echo ""
                "$ROOT/scripts/manage-tray.sh" status
                echo ""
                read -p "Press Enter to continue..."
                ;;
            0)
                break
                ;;
            *)
                echo -e "${RED}Invalid choice${NC}"
                sleep 1
                ;;
        esac
    done
}

wallpaper_menu() {
    while true; do
        show_header
        show_status
        echo -e "${BOLD}WALLPAPER MANAGEMENT${NC}"
        echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
        echo ""
        echo -e "${GREEN}1)${NC} List Wallpapers"
        echo -e "${GREEN}2)${NC} Show Current Wallpaper"
        echo -e "${GREEN}3)${NC} Set Wallpaper"
        echo -e "${RED}0)${NC} Back to Main Menu"
        echo ""
        echo -n "Enter your choice [0-3]: "
        read -r choice
        case $choice in
            1)
                echo ""
                "$ROOT/scripts/manage-wallpaper.sh" list
                echo ""
                read -p "Press Enter to continue..."
                ;;
            2)
                echo ""
                "$ROOT/scripts/manage-wallpaper.sh" current
                echo ""
                read -p "Press Enter to continue..."
                ;;
            3)
                echo ""
                echo -n "Enter wallpaper filename or path: "
                read -r wp
                echo ""
                "$ROOT/scripts/manage-wallpaper.sh" set "$wp"
                echo ""
                read -p "Press Enter to continue..."
                ;;
            0)
                break
                ;;
            *)
                echo -e "${RED}Invalid choice${NC}"
                sleep 1
                ;;
        esac
    done
}

autostart_menu() {
    echo ""
    echo -e "${BOLD}AUTOSTART MANAGEMENT${NC}"
    echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
    echo ""
    if [ -f "$ROOT/scripts/manage-autostart.sh" ]; then
        bash "$ROOT/scripts/manage-autostart.sh"
    else
        echo -e "${RED}Autostart manager not found${NC}"
    fi
    echo ""
    read -p "Press Enter to continue..."
}

fonts_menu() {
    while true; do
        show_header
        show_status
        echo -e "${BOLD}FONT MANAGEMENT${NC}"
        echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
        echo ""
        echo -e "${GREEN}1)${NC} List installed fonts"
        echo -e "${GREEN}2)${NC} List user fonts (~/.local/share/fonts)"
        echo -e "${GREEN}3)${NC} Show font exclusions"
        echo -e "${GREEN}4)${NC} Add font exclusion"
        echo -e "${GREEN}5)${NC} Install font file"
        echo -e "${GREEN}6)${NC} Rebuild font cache"
        echo -e "${GREEN}7)${NC} Font system info"
        echo -e "${RED}0)${NC} Back to Main Menu"
        echo ""
        echo -n "Enter your choice [0-7]: "
        read -r choice
        case $choice in
            1)
                echo ""
                "$ROOT/scripts/manage-fonts.sh" list
                echo ""
                read -p "Press Enter to continue..."
                ;;
            2)
                echo ""
                "$ROOT/scripts/manage-fonts.sh" user
                echo ""
                read -p "Press Enter to continue..."
                ;;
            3)
                echo ""
                "$ROOT/scripts/manage-fonts.sh" exclude
                echo ""
                read -p "Press Enter to continue..."
                ;;
            4)
                echo ""
                echo -n "Exclusion pattern (e.g., '*/Inter/web/*'): "
                read -r pattern
                echo ""
                if [ -z "$pattern" ]; then
                    echo -e "${RED}Pattern cannot be empty${NC}"
                else
                    "$ROOT/scripts/manage-fonts.sh" add-exclusion "$pattern"
                fi
                echo ""
                read -p "Press Enter to continue..."
                ;;
            5)
                echo ""
                echo -n "Font file path: "
                read -r fontfile
                echo ""
                if [ -z "$fontfile" ]; then
                    echo -e "${RED}File path cannot be empty${NC}"
                else
                    "$ROOT/scripts/manage-fonts.sh" install "$fontfile"
                fi
                echo ""
                read -p "Press Enter to continue..."
                ;;
            6)
                echo ""
                "$ROOT/scripts/manage-fonts.sh" rebuild
                echo ""
                read -p "Press Enter to continue..."
                ;;
            7)
                echo ""
                "$ROOT/scripts/manage-fonts.sh" info
                echo ""
                read -p "Press Enter to continue..."
                ;;
            0)
                break
                ;;
            *)
                echo -e "${RED}Invalid choice${NC}"
                sleep 1
                ;;
        esac
    done
}

per_monitor_wallpaper_menu() {
    while true; do
        show_header
        show_status
        echo -e "${BOLD}PER-MONITOR WALLPAPER MANAGEMENT${NC}"
        echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
        echo ""
        "$ROOT/scripts/manage-wallpapers.sh" list
        echo ""
        echo -e "${GREEN}1)${NC} List assignments"
        echo -e "${GREEN}2)${NC} Set wallpaper for a screen"
        echo -e "${GREEN}3)${NC} Clear wallpaper for a screen"
        echo -e "${GREEN}4)${NC} Apply to live session"
        echo -e "${RED}0)${NC} Back to Main Menu"
        echo ""
        echo -n "Enter your choice [0-4]: "
        read -r choice
        case $choice in
            1)
                echo ""
                "$ROOT/scripts/manage-wallpapers.sh" list
                echo ""
                read -p "Press Enter to continue..."
                ;;
            2)
                echo ""
                echo -n "Screen number (1-based): "
                read -r screen
                echo -n "Wallpaper filename or path: "
                read -r wp
                echo ""
                "$ROOT/scripts/manage-wallpapers.sh" set "$screen" "$wp"
                echo ""
                read -p "Press Enter to continue..."
                ;;
            3)
                echo ""
                echo -n "Screen number to clear: "
                read -r screen
                echo ""
                "$ROOT/scripts/manage-wallpapers.sh" clear "$screen"
                echo ""
                read -p "Press Enter to continue..."
                ;;
            4)
                echo ""
                "$ROOT/scripts/manage-wallpapers.sh" apply
                echo ""
                read -p "Press Enter to continue..."
                ;;
            0)
                break
                ;;
            *)
                echo -e "${RED}Invalid choice${NC}"
                sleep 1
                ;;
        esac
    done
}

notifications_menu() {
    while true; do
        show_header
        show_status
        echo -e "${BOLD}NOTIFICATION MANAGEMENT${NC}"
        echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
        echo ""
        echo -e "${GREEN}1)${NC} Show notification status"
        echo -e "${GREEN}2)${NC} Enable Do Not Disturb"
        echo -e "${GREEN}3)${NC} Disable Do Not Disturb"
        echo -e "${GREEN}4)${NC} List apps with custom notification settings"
        echo -e "${GREEN}5)${NC} Restore default notification settings"
        echo -e "${RED}0)${NC} Back to Main Menu"
        echo ""
        echo -n "Enter your choice [0-5]: "
        read -r choice
        case $choice in
            1)
                echo ""
                "$ROOT/scripts/manage-notifications.sh" status
                echo ""
                read -p "Press Enter to continue..."
                ;;
            2)
                echo ""
                "$ROOT/scripts/manage-notifications.sh" enable-dnd
                echo ""
                read -p "Press Enter to continue..."
                ;;
            3)
                echo ""
                "$ROOT/scripts/manage-notifications.sh" disable-dnd
                echo ""
                read -p "Press Enter to continue..."
                ;;
            4)
                echo ""
                "$ROOT/scripts/manage-notifications.sh" list-apps
                echo ""
                read -p "Press Enter to continue..."
                ;;
            5)
                echo ""
                "$ROOT/scripts/manage-notifications.sh" reset
                echo ""
                read -p "Press Enter to continue..."
                ;;
            0)
                break
                ;;
            *)
                echo -e "${RED}Invalid choice${NC}"
                sleep 1
                ;;
        esac
    done
}

dock_config_menu() {
    echo ""
    echo -e "${BOLD}DOCK CONFIGURATION${NC}"
    echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
    echo ""
    "$ROOT/scripts/manage-dock.sh" config 2>/dev/null || true
    echo ""
    echo -e "${YELLOW}Edit with:${NC} nano $ROOT/scripts/dock-config"
    echo -e "${YELLOW}Then run:${NC} ./quick-update.sh or ./apply.sh to apply changes"
    echo ""
    read -p "Press Enter to continue..."
}

topbar_config_menu() {
    echo ""
    echo -e "${BOLD}TOP BAR CONFIGURATION${NC}"
    echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
    echo ""
    if [ -f "$ROOT/scripts/topbar-config" ]; then
        cat "$ROOT/scripts/topbar-config"
        echo ""
        echo -e "${YELLOW}Edit with:${NC} nano $ROOT/scripts/topbar-config"
        echo -e "${YELLOW}Then run:${NC} ./quick-update.sh or ./apply.sh to apply changes"
    else
        echo -e "${RED}Top bar config not found${NC}"
    fi
    echo ""
    read -p "Press Enter to continue..."
}

topbar_menu() {
    while true; do
        show_header
        show_status
        echo -e "${BOLD}TOP BAR MANAGEMENT${NC}"
        echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
        echo ""
        echo -e "${GREEN}1)${NC} Show Status"
        echo -e "${GREEN}2)${NC} List Config"
        echo -e "${GREEN}3)${NC} Toggle App Menu"
        echo -e "${GREEN}4)${NC} Toggle Pager"
        echo -e "${GREEN}5)${NC} Toggle Network Speed Visibility"
        echo -e "${GREEN}6)${NC} Set Network Speed Mode (dual/download/upload)"
        echo -e "${GREEN}7)${NC} Set Network Speed Labels (on/off)"
        echo -e "${GREEN}8)${NC} Toggle System Tray"
        echo -e "${GREEN}9)${NC} Toggle Clock"
        echo -e "${GREEN}10)${NC} Reset Top Bar Defaults"
        echo -e "${RED}0)${NC} Back to Main Menu"
        echo ""
        echo -n "Enter your choice [0-10]: "
        read -r choice
        case $choice in
            1) echo ""; "$ROOT/scripts/manage-topbar.sh" status; echo ""; read -p "Press Enter to continue..." ;;
            2) echo ""; "$ROOT/scripts/manage-topbar.sh" list; echo ""; read -p "Press Enter to continue..." ;;
            3) echo ""; "$ROOT/scripts/manage-topbar.sh" toggle appmenu; echo ""; read -p "Press Enter to continue..." ;;
            4) echo ""; "$ROOT/scripts/manage-topbar.sh" toggle pager; echo ""; read -p "Press Enter to continue..." ;;
            5) echo ""; "$ROOT/scripts/manage-topbar.sh" toggle netspeed; echo ""; read -p "Press Enter to continue..." ;;
            6)
                echo ""
                echo -n "Mode (dual/download/upload): "
                read -r mode
                echo ""
                [ -n "$mode" ] && "$ROOT/scripts/manage-topbar.sh" netspeed-mode "$mode" || echo -e "${RED}Mode required${NC}"
                echo ""; read -p "Press Enter to continue..."
                ;;
            7)
                echo ""
                echo -n "Labels (on/off): "
                read -r labels
                echo ""
                [ -n "$labels" ] && "$ROOT/scripts/manage-topbar.sh" netspeed-labels "$labels" || echo -e "${RED}Value required${NC}"
                echo ""; read -p "Press Enter to continue..."
                ;;
            8) echo ""; "$ROOT/scripts/manage-topbar.sh" toggle tray; echo ""; read -p "Press Enter to continue..." ;;
            9) echo ""; "$ROOT/scripts/manage-topbar.sh" toggle clock; echo ""; read -p "Press Enter to continue..." ;;
            10) echo ""; "$ROOT/scripts/manage-topbar.sh" reset; echo ""; read -p "Press Enter to continue..." ;;
            0) break ;;
            *) echo -e "${RED}Invalid choice${NC}"; sleep 1 ;;
        esac
    done
}

nightlight_menu() {
    while true; do
        show_header
        show_status
        echo -e "${BOLD}NIGHT COLOR MANAGEMENT${NC}"
        echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
        echo ""
        "$ROOT/scripts/manage-nightlight.sh" status
        echo ""
        echo -e "${GREEN}1)${NC} Enable Night Color (Automatic, 4500K)"
        echo -e "${GREEN}2)${NC} Enable Night Color (Timings)"
        echo -e "${GREEN}3)${NC} Disable Night Color"
        echo -e "${GREEN}4)${NC} Set Custom Schedule"
        echo -e "${RED}0)${NC} Back to Main Menu"
        echo ""
        echo -n "Enter your choice [0-4]: "
        read -r choice
        case $choice in
            1)
                echo ""
                "$ROOT/scripts/manage-nightlight.sh" enable Automatic 4500
                echo ""
                read -p "Press Enter to continue..."
                ;;
            2)
                echo ""
                "$ROOT/scripts/manage-nightlight.sh" enable Timings 4500
                echo ""
                read -p "Press Enter to continue..."
                ;;
            3)
                echo ""
                "$ROOT/scripts/manage-nightlight.sh" disable
                echo ""
                read -p "Press Enter to continue..."
                ;;
            4)
                echo ""
                echo -n "Start time (HH:MM, e.g., 22:00): "
                read -r start
                echo -n "End time (HH:MM, e.g., 06:00): "
                read -r end
                echo ""
                "$ROOT/scripts/manage-nightlight.sh" schedule "$start" "$end"
                echo ""
                read -p "Press Enter to continue..."
                ;;
            0)
                break
                ;;
            *)
                echo -e "${RED}Invalid choice${NC}"
                sleep 1
                ;;
        esac
    done
}

kwin_rules_menu() {
    while true; do
        show_header
        show_status
        echo -e "${BOLD}KWIN WINDOW RULES MANAGEMENT${NC}"
        echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
        echo ""
        "$ROOT/scripts/manage-kwin-rules.sh" list
        echo ""
        echo -e "${GREEN}1)${NC} List all rules"
        echo -e "${GREEN}2)${NC} Show rule details"
        echo -e "${GREEN}3)${NC} Add a new rule"
        echo -e "${GREEN}4)${NC} Remove a rule"
        echo -e "${GREEN}5)${NC} Apply rules to KWin (copy + reconfigure)"
        echo -e "${RED}0)${NC} Back to Main Menu"
        echo ""
        echo -n "Enter your choice [0-5]: "
        read -r choice
        case $choice in
            1)
                echo ""
                "$ROOT/scripts/manage-kwin-rules.sh" list
                echo ""
                read -p "Press Enter to continue..."
                ;;
            2)
                echo ""
                echo -n "Enter rule name: "
                read -r rname
                echo ""
                if [ -z "$rname" ]; then
                    echo -e "${RED}Rule name cannot be empty${NC}"
                else
                    "$ROOT/scripts/manage-kwin-rules.sh" show "$rname"
                fi
                echo ""
                read -p "Press Enter to continue..."
                ;;
            3)
                echo ""
                echo -n "Rule name (e.g., 'My App'): "
                read -r rname
                echo -n "Window class (e.g., org.myapp.App): "
                read -r wmclass
                echo -n "Desktop number (optional, press Enter to skip): "
                read -r rdesktop
                echo -n "Borderless? (true/false, default false): "
                read -r rnoblord
                echo -n "Keep above? (true/false, default false): "
                read -r rkeepabove
                echo ""
                [ -z "$rnoblord" ] && rnoblord="false"
                [ -z "$rkeepabove" ] && rkeepabove="false"
                "$ROOT/scripts/manage-kwin-rules.sh" add "$rname" "$wmclass" "$rdesktop" "$rnoblord" "$rkeepabove"
                echo ""
                read -p "Press Enter to continue..."
                ;;
            4)
                echo ""
                echo -n "Rule name to remove: "
                read -r rname
                echo ""
                if [ -z "$rname" ]; then
                    echo -e "${RED}Rule name cannot be empty${NC}"
                else
                    "$ROOT/scripts/manage-kwin-rules.sh" remove "$rname"
                fi
                echo ""
                read -p "Press Enter to continue..."
                ;;
            5)
                echo ""
                "$ROOT/scripts/manage-kwin-rules.sh" apply
                echo ""
                read -p "Press Enter to continue..."
                ;;
            0)
                break
                ;;
            *)
                echo -e "${RED}Invalid choice${NC}"
                sleep 1
                ;;
        esac
    done
}

sddm_menu() {
    while true; do
        show_header
        show_status
        echo -e "${BOLD}SDDM LOGIN SCREEN MANAGEMENT${NC}"
        echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
        echo ""
        echo -e "${GREEN}1)${NC} Show Status"
        echo -e "${GREEN}2)${NC} Install Orchis-Mac Theme"
        echo -e "${GREEN}3)${NC} Reinstall Orchis-Mac Theme (Force)"
        echo -e "${RED}0)${NC} Back to Main Menu"
        echo ""
        echo -n "Enter your choice [0-3]: "
        read -r choice
        case $choice in
            1)
                echo ""
                "$ROOT/scripts/manage-sddm.sh" status
                echo ""
                read -p "Press Enter to continue..."
                ;;
            2)
                echo ""
                "$ROOT/scripts/manage-sddm.sh" install
                echo ""
                read -p "Press Enter to continue..."
                ;;
            3)
                echo ""
                "$ROOT/scripts/manage-sddm.sh" reinstall
                echo ""
                read -p "Press Enter to continue..."
                ;;
            0)
                break
                ;;
            *)
                echo -e "${RED}Invalid choice${NC}"
                sleep 1
                ;;
        esac
    done
}

splash_menu() {
    while true; do
        show_header
        show_status
        echo -e "${BOLD}PLASMA SPLASH SCREEN MANAGEMENT${NC}"
        echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
        echo ""
        echo -e "${GREEN}1)${NC} List Available Splash Themes"
        echo -e "${GREEN}2)${NC} Show Current Splash"
        echo -e "${GREEN}3)${NC} Set Splash Theme"
        echo -e "${GREEN}4)${NC} Reset to Look-and-Feel Default"
        echo -e "${RED}0)${NC} Back to Main Menu"
        echo ""
        echo -n "Enter your choice [0-4]: "
        read -r choice
        case $choice in
            1)
                echo ""
                "$ROOT/scripts/manage-splash.sh" list
                echo ""
                read -p "Press Enter to continue..."
                ;;
            2)
                echo ""
                "$ROOT/scripts/manage-splash.sh" current
                echo ""
                read -p "Press Enter to continue..."
                ;;
            3)
                echo ""
                "$ROOT/scripts/manage-splash.sh" list
                echo ""
                echo -n "Enter theme name to set: "
                read -r theme
                echo ""
                if [ -n "$theme" ]; then
                    "$ROOT/scripts/manage-splash.sh" set "$theme"
                fi
                echo ""
                read -p "Press Enter to continue..."
                ;;
            4)
                echo ""
                "$ROOT/scripts/manage-splash.sh" reset
                echo ""
                read -p "Press Enter to continue..."
                ;;
            0)
                break
                ;;
            *)
                echo -e "${RED}Invalid choice${NC}"
                sleep 1
                ;;
        esac
    done
}

gtk_menu() {
    while true; do
        show_header
        show_status
        echo -e "${BOLD}GTK THEME MANAGEMENT${NC}"
        echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
        echo ""
        echo -e "${GREEN}1)${NC} Show Status"
        echo -e "${GREEN}2)${NC} Set Orchis-Dark"
        echo -e "${GREEN}3)${NC} Set Breeze (Light)"
        echo -e "${GREEN}4)${NC} Set Custom Theme"
        echo -e "${RED}0)${NC} Back to Main Menu"
        echo ""
        echo -n "Enter your choice [0-4]: "
        read -r choice
        case $choice in
            1)
                echo ""
                "$ROOT/scripts/manage-gtk.sh" status
                echo ""
                read -p "Press Enter to continue..."
                ;;
            2)
                echo ""
                "$ROOT/scripts/manage-gtk.sh" dark
                echo ""
                read -p "Press Enter to continue..."
                ;;
            3)
                echo ""
                "$ROOT/scripts/manage-gtk.sh" light
                echo ""
                read -p "Press Enter to continue..."
                ;;
            4)
                echo ""
                echo -n "Enter theme name: "
                read -r theme
                echo ""
                if [ -n "$theme" ]; then
                    "$ROOT/scripts/manage-gtk.sh" set "$theme"
                fi
                echo ""
                read -p "Press Enter to continue..."
                ;;
            0)
                break
                ;;
            *)
                echo -e "${RED}Invalid choice${NC}"
                sleep 1
                ;;
        esac
    done
}

power_menu() {
    while true; do
        show_header
        show_status
        echo -e "${BOLD}POWER MANAGEMENT${NC}"
        echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
        echo ""
        echo -e "${GREEN}1)${NC} Show Status"
        echo -e "${GREEN}2)${NC} Performance Mode"
        echo -e "${GREEN}3)${NC} Balanced Mode"
        echo -e "${GREEN}4)${NC} Power Saver Mode"
        echo -e "${RED}0)${NC} Back to Main Menu"
        echo ""
        echo -n "Enter your choice [0-4]: "
        read -r choice
        case $choice in
            1)
                echo ""
                "$ROOT/scripts/manage-power.sh" status
                echo ""
                read -p "Press Enter to continue..."
                ;;
            2)
                echo ""
                "$ROOT/scripts/manage-power.sh" performance
                echo ""
                read -p "Press Enter to continue..."
                ;;
            3)
                echo ""
                "$ROOT/scripts/manage-power.sh" balanced
                echo ""
                read -p "Press Enter to continue..."
                ;;
            4)
                echo ""
                "$ROOT/scripts/manage-power.sh" powersave
                echo ""
                read -p "Press Enter to continue..."
                ;;
            0)
                break
                ;;
            *)
                echo -e "${RED}Invalid choice${NC}"
                sleep 1
                ;;
        esac
    done
}

fonts_menu() {
    while true; do
        show_header
        show_status
        echo -e "${BOLD}FONT MANAGEMENT${NC}"
        echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
        echo ""
        echo -e "${GREEN}1)${NC} List Installed Fonts"
        echo -e "${GREEN}2)${NC} List User Fonts"
        echo -e "${GREEN}3)${NC} Show Font Exclusions"
        echo -e "${GREEN}4)${NC} Rebuild Font Cache"
        echo -e "${GREEN}5)${NC} Font Info"
        echo -e "${RED}0)${NC} Back to Main Menu"
        echo ""
        echo -n "Enter your choice [0-5]: "
        read -r choice
        case $choice in
            1)
                echo ""
                "$ROOT/scripts/manage-fonts.sh" list
                echo ""
                read -p "Press Enter to continue..."
                ;;
            2)
                echo ""
                "$ROOT/scripts/manage-fonts.sh" installed
                echo ""
                read -p "Press Enter to continue..."
                ;;
            3)
                echo ""
                "$ROOT/scripts/manage-fonts.sh" exclusions
                echo ""
                read -p "Press Enter to continue..."
                ;;
            4)
                echo ""
                "$ROOT/scripts/manage-fonts.sh" rebuild
                echo ""
                read -p "Press Enter to continue..."
                ;;
            5)
                echo ""
                "$ROOT/scripts/manage-fonts.sh" info
                echo ""
                read -p "Press Enter to continue..."
                ;;
            0)
                break
                ;;
            *)
                echo -e "${RED}Invalid choice${NC}"
                sleep 1
                ;;
        esac
    done
}

# Main loop
while true; do
    show_header
    show_status
    show_menu
    read -r choice
            case $choice in
        1)
            apply_menu
            ;;
        2)
            echo ""
            echo -e "${YELLOW}Toggling theme...${NC}"
            "$ROOT/scripts/toggle-theme.sh"
            echo ""
            read -p "Press Enter to continue..."
            ;;
        3)
            echo ""
            "$ROOT/status.sh"
            echo ""
            read -p "Press Enter to continue..."
            ;;
        4)
            echo ""
            "$ROOT/doctor.sh"
            echo ""
            read -p "Press Enter to continue..."
            ;;
        5)
            echo ""
            "$ROOT/verify.sh"
            echo ""
            read -p "Press Enter to continue..."
            ;;
        6)
            echo ""
            echo -e "${YELLOW}Running preflight check...${NC}"
            "$ROOT/scripts/preflight-check.sh" --light
            echo ""
            read -p "Press Enter to continue..."
            ;;
        7)
            dock_menu
            ;;
        8)
            wallpaper_menu
            ;;
        9)
            per_monitor_wallpaper_menu
            ;;
        10)
            autostart_menu
            ;;
        11)
            dock_config_menu
            ;;
        12)
            topbar_config_menu
            ;;
        13)
            kwin_rules_menu
            ;;
        14)
            nightlight_menu
            ;;
        15)
            fonts_menu
            ;;
        16)
            notifications_menu
            ;;
        17)
            echo ""
            "$ROOT/quick-update.sh"
            echo ""
            read -p "Press Enter to continue..."
            ;;
        18)
            echo ""
            echo -e "${YELLOW}Creating backup...${NC}"
            "$ROOT/backup.sh"
            echo ""
            read -p "Press Enter to continue..."
            ;;
        19)
            echo ""
            echo -e "${YELLOW}Rolling back...${NC}"
            "$ROOT/rollback.sh"
            echo ""
            read -p "Press Enter to continue..."
            ;;
        20)
            echo ""
            echo -e "${YELLOW}Syncing current config...${NC}"
            "$ROOT/sync.sh"
            echo ""
            read -p "Press Enter to continue..."
            ;;
        21)
            echo ""
            "$ROOT/detect.sh"
            echo ""
            read -p "Press Enter to continue..."
            ;;
        22)
            echo ""
            "$ROOT/scripts/manage-profile.sh" list
            echo ""
            echo -n "Enter profile name to export: "
            read -r pname
            echo ""
            if [ -z "$pname" ]; then
                echo -e "${RED}Profile name cannot be empty${NC}"
            else
                "$ROOT/scripts/manage-profile.sh" export "$pname"
            fi
            echo ""
            read -p "Press Enter to continue..."
            ;;
        23)
            echo ""
            "$ROOT/scripts/manage-profile.sh" list
            echo ""
            echo -n "Enter profile name to import (or 'show <name>' not supported here, use name only): "
            read -r pname
            echo ""
            if [ -z "$pname" ]; then
                echo -e "${RED}Profile name cannot be empty${NC}"
            else
                "$ROOT/scripts/manage-profile.sh" show "$pname" || true
                echo ""
                echo -n "Import this profile now? [y/N]: "
                read -r yn
                case "$yn" in
                    y|Y) "$ROOT/scripts/manage-profile.sh" import "$pname" ;;
                    *) echo "Skipped import." ;;
                esac
            fi
            echo ""
            read -p "Press Enter to continue..."
            ;;
        24)
            echo ""
            "$ROOT/install-deps.sh"
            echo ""
            read -p "Press Enter to continue..."
            ;;
        25)
            echo ""
            "$ROOT/reset.sh"
            echo ""
            read -p "Press Enter to continue..."
            ;;
        26)
            tray_menu
            ;;
        27)
            topbar_menu
            ;;
        28)
            splash_menu
            ;;
        29)
            sddm_menu
            ;;
        30)
            gtk_menu
            ;;
        31)
            power_menu
            ;;
        32)
            echo ""
            "$ROOT/scripts/clean-backups.sh"
            echo ""
            read -p "Press Enter to continue..."
            ;;
        33)
            echo ""
            "$ROOT/scripts/manage-cursor.sh" status
            echo ""
            read -p "Press Enter to continue..."
            ;;
        34)
            echo ""
            "$ROOT/scripts/manage-icons.sh" status
            echo ""
            read -p "Press Enter to continue..."
            ;;
        0)
            echo ""
            echo -e "${GREEN}Thanks for using spectre-desktop!${NC}"
            exit 0
            ;;
        *)
            echo -e "${RED}Invalid choice${NC}"
            sleep 1
            ;;
    esac
done
