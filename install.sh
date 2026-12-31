#!/usr/bin/env bash
# ==============================================================================
# shaula-grub-theme installer & switcher
# Works on any GRUB2 Linux distro (Arch, CachyOS, Ubuntu, Debian, Fedora, openSUSE)
# - Auto-detects /boot/grub vs /boot/grub2, display resolution, and boot entries
# - Non-destructive: backs up /etc/default/grub and supports clean --uninstall
# ==============================================================================
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
VN_GRUB="$REPO_DIR/vn-grub"

THEME_NAME="shaula-grub"
PACK="shaula"
PALETTE=""
LANG_CODE="en"
RES=""
BG_PATH=""
FAST_FLAG=""
SWITCH_TO=""
UNINSTALL=0

usage() {
  cat <<EOF
Usage: sudo ./install.sh [options]

Options:
  --pack <name>        Character pack ID or path (default: shaula)
  --palette <name>     Duotone palette: shaula_warm (default), monitoring_blue, monochrome
  --res <WxH>          Resolution override (e.g. 1920x1080, 2560x1600; auto-detected by default)
  --bg <path>          Optional custom background image (uses bundled manga hallway by default)
  --lang <en>          Dialogue language (default: en)
  --fast               Quantize PNGs to 256 colors for fastest GRUB CPU rendering
  --theme-name <name>  Theme folder name under /boot/grub*/themes (default: shaula-grub)
  --switch <name>      Switch active GRUB_THEME to another theme under /boot/grub*/themes
  --uninstall          Remove this theme and restore previous GRUB_THEME (if any)
  -h, --help           Show this help message
EOF
}

while [ $# -gt 0 ]; do
  case "$1" in
    --pack)       PACK="$2"; shift 2 ;;
    --palette)    PALETTE="$2"; shift 2 ;;
    --res)        RES="$2"; shift 2 ;;
    --bg)         BG_PATH="$2"; shift 2 ;;
    --lang)       LANG_CODE="$2"; shift 2 ;;
    --fast)       FAST_FLAG="--fast"; shift ;;
    --theme-name) THEME_NAME="$2"; shift 2 ;;
    --switch)     SWITCH_TO="$2"; shift 2 ;;
    --uninstall)  UNINSTALL=1; shift ;;
    -h|--help)    usage; exit 0 ;;
    *)            echo "Unknown option: $1" >&2; usage; exit 1 ;;
  esac
done

if [ "$EUID" -ne 0 ]; then
  echo "Please run with sudo: sudo $0 $*" >&2
  exit 1
fi

# Detect GRUB layout & mkconfig tool
if [ -d /boot/grub ]; then
  GRUB_DIR="/boot/grub"
elif [ -d /boot/grub2 ]; then
  GRUB_DIR="/boot/grub2"
else
  echo "Could not find /boot/grub or /boot/grub2 (this theme requires GRUB2)." >&2
  exit 1
fi

GRUB_CFG="$GRUB_DIR/grub.cfg"
GRUB_DEFAULT="/etc/default/grub"
THEMES_ROOT="$GRUB_DIR/themes"
THEME_DEST="$THEMES_ROOT/$THEME_NAME"
PREV_FILE="$THEMES_ROOT/.${THEME_NAME}.prev-theme"

if command -v grub-mkconfig >/dev/null 2>&1; then
  MKCONFIG=(grub-mkconfig -o "$GRUB_CFG")
elif command -v grub2-mkconfig >/dev/null 2>&1; then
  MKCONFIG=(grub2-mkconfig -o "$GRUB_CFG")
elif command -v update-grub >/dev/null 2>&1; then
  MKCONFIG=(update-grub)
else
  echo "Neither grub-mkconfig, grub2-mkconfig, nor update-grub was found." >&2
  exit 1
fi

backup_grub_default() {
  if [ -f "$GRUB_DEFAULT" ]; then
    local bak="${GRUB_DEFAULT}.bak.$(date +%Y%m%d%H%M%S)"
    cp -a "$GRUB_DEFAULT" "$bak"
    echo "==> Backed up $GRUB_DEFAULT -> $bak"
  else
    : > "$GRUB_DEFAULT"
  fi
}

set_grub_theme() {
  local target_txt="$1"
  if [ ! -f "$target_txt" ]; then
    echo "Theme file not found: $target_txt" >&2
    exit 1
  fi
  backup_grub_default

  local cur_line
  cur_line="$(grep -E '^GRUB_THEME=' "$GRUB_DEFAULT" | tail -n 1 || true)"
  if [ -n "$cur_line" ] && [ "$cur_line" != "GRUB_THEME=\"${target_txt}\"" ]; then
    mkdir -p "$THEMES_ROOT"
    printf '%s\n' "$cur_line" > "$PREV_FILE"
  fi

  local line="GRUB_THEME=\"${target_txt}\""
  if grep -q '^GRUB_THEME=' "$GRUB_DEFAULT"; then
    sed -i "s|^GRUB_THEME=.*|${line}|" "$GRUB_DEFAULT"
  else
    printf '\n%s\n' "$line" >> "$GRUB_DEFAULT"
  fi

  echo "==> Regenerating $GRUB_CFG..."
  "${MKCONFIG[@]}"
  echo "==> Active GRUB theme is now: $target_txt"
}

if [ "$UNINSTALL" -eq 1 ]; then
  backup_grub_default
  if [ -f "$PREV_FILE" ]; then
    prev_line="$(cat "$PREV_FILE")"
    if grep -q '^GRUB_THEME=' "$GRUB_DEFAULT"; then
      sed -i "s|^GRUB_THEME=.*|${prev_line}|" "$GRUB_DEFAULT"
    else
      printf '\n%s\n' "$prev_line" >> "$GRUB_DEFAULT"
    fi
    rm -f "$PREV_FILE"
    echo "==> Restored previous theme setting: $prev_line"
  else
    sed -i '/^GRUB_THEME=/d' "$GRUB_DEFAULT"
    echo "==> Removed GRUB_THEME from $GRUB_DEFAULT"
  fi
  rm -rf "$THEME_DEST"
  echo "==> Regenerating $GRUB_CFG..."
  "${MKCONFIG[@]}"
  echo "==> Uninstalled $THEME_NAME cleanly."
  exit 0
fi

if [ -n "$SWITCH_TO" ]; then
  set_grub_theme "$THEMES_ROOT/$SWITCH_TO/theme.txt"
  exit 0
fi

# Verify Python dependencies before building
if ! python3 -c "import PIL, numpy" >/dev/null 2>&1; then
  cat >&2 <<EOF
Missing Python dependencies (Pillow and numpy). Install them first:
  Arch / CachyOS:  sudo pacman -S python-pillow python-numpy
  Ubuntu / Debian: sudo apt install python3-pil python3-numpy
  Fedora:          sudo dnf install python3-pillow python3-numpy
EOF
  exit 1
fi

STAGE_DIR="$(mktemp -d)"
trap 'rm -rf "$STAGE_DIR"' EXIT

BUILD_ARGS=(build --pack "$PACK" --grub-cfg "$GRUB_CFG" --out "$STAGE_DIR")
[ -n "$PALETTE" ] && BUILD_ARGS+=(--palette "$PALETTE")
[ -n "$LANG_CODE" ] && BUILD_ARGS+=(--lang "$LANG_CODE")
[ -n "$RES" ] && BUILD_ARGS+=(--res "$RES")
[ -n "$BG_PATH" ] && BUILD_ARGS+=(--bg "$BG_PATH")
[ -n "$FAST_FLAG" ] && BUILD_ARGS+=("$FAST_FLAG")

echo "==> Building vn-grub theme (pack=$PACK)..."
python3 "$VN_GRUB" "${BUILD_ARGS[@]}"

echo "==> Installing to $THEME_DEST..."
rm -rf "$THEME_DEST"
mkdir -p "$THEME_DEST"
cp -a "$STAGE_DIR/." "$THEME_DEST/"
chmod -R a+rX "$THEME_DEST"

set_grub_theme "$THEME_DEST/theme.txt"
echo "==> Done! To revert anytime: sudo $0 --uninstall"
