#!/usr/bin/env bash
# OpenCode Telegram Bot — easy installer
# Run as the OS user that will own the bot and the OpenCode account.
set -euo pipefail
set +x
umask 077

# The installer UI is largely Persian. On minimal systems (e.g. Arch with
# no generated locale) bash may start in the C/POSIX locale, where
# multibyte text is counted/sliced by bytes and terminals substitute '?'
# for glyphs. Switch to C.UTF-8 (built into glibc/musl, no locale-gen
# needed) when available so bash and child tools handle UTF-8 correctly.
if ! locale charmap 2>/dev/null | grep -qi 'utf'; then
  if locale -a 2>/dev/null | grep -qiE '^C\.utf-?8$'; then
    export LC_ALL=C.UTF-8
  fi
fi

# The Linux virtual console (TERM=linux) has no bidirectional shaping and
# its font lacks many Persian/emoji glyphs, so Persian UI text renders
# reversed with '?' substitutions there. Use the English UI on the
# console; graphical/SSH terminals keep Persian.
UI_EN=0
if [[ ${TERM:-} == "linux" || ${TERM:-} == "dumb" ]]; then
  UI_EN=1
elif [[ -z ${SSH_CONNECTION:-} && -z ${SSH_TTY:-} && ( ${TERM:-} == screen* || ${TERM:-} == tmux* ) ]]; then
  # tmux/screen started from the bare console inherits its font limits.
  UI_EN=1
fi

REPO=${OPENCODE_REPO_URL:-https://github.com/mashkouk/opencode-telegram-bot.git}
base=${OPENCODE_INSTALL_ROOT:-${XDG_DATA_HOME:-$HOME/.local/share}/opencode-telegram-installer}
app_home=${OPENCODE_TELEGRAM_HOME:-${XDG_CONFIG_HOME:-$HOME/.config}/opencode-telegram-bot}
export OPENCODE_TELEGRAM_HOME="$app_home"
export PATH="$base/node/bin:$base/opencode/bin:$PATH"

SERVICE_NAME=opencode-telegram-bot
SERVICE_FILE=/etc/systemd/system/${SERVICE_NAME}.service

# ---------------------------------------------------------------- UI helpers
if [[ -t 1 && -z ${NO_COLOR:-} && ${TERM:-dumb} != dumb ]]; then
  R=$'\033[0m'; B=$'\033[1m'; D=$'\033[2m'
  RED=$'\033[31m'; GRN=$'\033[32m'; YEL=$'\033[33m'; BLU=$'\033[34m'
  MAG=$'\033[35m'; CYN=$'\033[36m'; WHT=$'\033[97m'
else
  R=''; B=''; D=''; RED=''; GRN=''; YEL=''; BLU=''; MAG=''; CYN=''; WHT=''
fi

declare -a _UI_FA=(
  '🚀 نصب کامل و یک‌مرحله‌ای'
  'نصب کامل و راه‌اندازی (تک‌مرحله‌ای)'
  'این گزینه همه‌چیز را خودکار انجام می‌دهد:'
  'ربات شروع شد ولی پیام آماده‌شدن در لاگ دیده نشد.'
  'برای اجرای خودکار بعد از ریبوت، اسکریپت را با sudo اجرا کن یا از منو سرویس systemd را نصب کن.'
  'اگر تلگرامت قدیمی است و پیام‌ها را نشان نمی‌دهد، حالت سازگاری را روشن کن.'
  'این گزینه به ترمینال تعاملی نیاز دارد. از SSH با ترمینال اجرا کن.'
  'نصب پیش‌نیازها → Node.js → OpenCode → ورود حساب → تنظیم ربات → سرویس → اجرا'
  'حالت سازگاری با تلگرام قدیمی فعال شود؟'
  'حالت سازگاری تلگرام قدیمی'
  'حذف سرویس systemd به دسترسی root نیاز دارد.'
  'نصب سرویس systemd به دسترسی root نیاز دارد (با sudo اجرا کن).'
  'نصب نیست. با مدیر بسته سیستم نصبش کن و دوباره اجرا کن.'
  'مدیر بسته شناسایی نشد. git/curl/xz را دستی نصب کن.'
  'معماری پشتیبانی نمی‌شود؛ Node.js را دستی نصب کن.'
  'این نسخه از نصب‌کننده کامل نیست.'
  'پوشه نصب ناقص است. آن را حذف کن و دوباره اجرا کن.'
  'حالا منوی ورود OpenCode باز می‌شود. ارائه‌دهنده را انتخاب و مراحل را دنبال کن.'
  'ورود انجام نشد؛ بعداً از منو دوباره تلاش کن.'
  'OpenCode نصب نیست. اول گزینه نصب OpenCode را اجرا کن.'
  'FFmpeg را با مدیر بسته سیستم نصب کن.'
  'نصب FFmpeg برای تحلیل ویدیو؟ (اختیاری)'
  'FFmpeg و ffprobe از قبل نصب هستند'
  'تنظیمات پیشرفته (.env کامل)'
  'تنظیم توکن و مشخصات ربات'
  'ورود / تغییر حساب OpenCode'
  'نصب Node.js (نسخه '
  'در تلگرام به '
  'پیام /start بده.'
  'سرویس OpenCode فعال است:'
  'OpenCode موجود است:'
  'این ابزارها نصب نیستند:'
  'برنامه '\'''
  'نصب OpenCode CLI'
  'نصب سرویس systemd'
  'حذف سرویس systemd'
  'نصب FFmpeg'
  'دریافت کد از GitHub'
  'بررسی پیش‌نیازهای سیستم'
  'راه‌اندازی سرویس OpenCode'
  'بررسی حساب OpenCode'
  'ساخت ربات (build)'
  'تنظیمات ربات'
  'نصب مرحله‌به‌مرحله'
  'ربات با موفقیت اجرا شد'
  'ربات با موفقیت ساخته شد'
  'ربات متوقف شد'
  'ربات فعال شد'
  'ربات همین حالا اجرا شود؟'
  'حالت سازگاری فعال شد'
  'حالت مدرن (Rich text) فعال می‌ماند'
  'حساب OpenCode متصل است'
  'هیچ حسابی متصل نیست.'
  'سرویس systemd اجرا شد'
  'سرویس systemd حذف شد'
  'نصب OpenCode ناموفق بود.'
  'سرویس OpenCode بالا نیامد.'
  'FFmpeg نصب شد'
  'OpenCode را همین‌جا نصب کنیم؟'
  'شروع کنیم؟'
  'فقط چند مقدار لازم است. Enter یعنی مقدار پیشنهادی.'
  'پیش‌نیازها آماده‌اند'
  'تنظیمات ذخیره شد'
  'گزینه نامعتبر است.'
  'هنوز لاگی وجود ندارد.'
  '۳۰ خط آخر لاگ:'
  'ترمینال تعاملی در دسترس نیست.'
  'systemd در دسترس نیست.'
  'اول ربات را نصب کن.'
  'اول ربات را نصب/ساخت کن.'
  'Node.js اجرا نشد.'
  'منتظر لاگ بمان'
  'ری‌استارت شد'
  '✅ نصب کامل شد!'
  '🚀 شروع سریع'
  '⚙️  تنظیمات'
  '🎛️  کنترل ربات'
  '🧰 ابزار'
  'نصب کامل و راه‌اندازی'
  'نصب‌کننده آسان — Easy Installer'
  '← توصیه‌شده'
  'لغو شد.'
  '● فعال'
  '● متوقف'
  'وضعیت:'
  'توکن:'
  'انتخاب:'
  'نصب نیست'
  'کنترل ربات'
  'تنظیمات'
  'ابزار'
  'شروع سریع'
  'خروج'
  'ورود حساب'
  'تنظیم ربات'
  'نصب و فعال شد'
  'سرویس'
  'وضعیت'
  'ربات'
  'لاگ‌ها'
  'بررسی'
  '🚀 '
  '🤖  '
  '⚙️  '
  '🎛️  '
  '🧰 '
  '→'
  'شروع'
  'توقف'
  'ری‌استارت'
)

declare -a _UI_EN=(
  'Full one-step install'
  'Full install & start (one-step)'
  'This option does everything automatically:'
  'Bot started but no ready message was seen in the log.'
  'To auto-start after reboot, run with sudo or install the systemd service from the menu.'
  'If your Telegram is old and messages are not shown, enable compatibility mode.'
  'This option needs an interactive terminal. Run it over SSH with a terminal.'
  'prerequisites -> Node.js -> OpenCode -> account login -> bot config -> service -> run'
  'Enable legacy Telegram compatibility mode?'
  'Legacy Telegram compatibility mode'
  'Removing the systemd service requires root access.'
  'Installing the systemd service requires root (run with sudo).'
  'is not installed. Install it with your system package manager and run again.'
  'No package manager detected. Install git/curl/xz manually.'
  'Unsupported architecture; install Node.js manually.'
  'This installer copy is incomplete.'
  'Install folder is incomplete. Remove it and run again.'
  'The OpenCode login menu opens now. Pick a provider and follow the steps.'
  'Login failed; try again from the menu later.'
  'OpenCode is not installed. Run the OpenCode install option first.'
  'Install FFmpeg with your system package manager.'
  'Install FFmpeg for video analysis? (optional)'
  'FFmpeg and ffprobe are already installed'
  'Advanced settings (full .env)'
  'Configure bot token & settings'
  'OpenCode login / switch account'
  'Installing Node.js (version '
  'In Telegram, message '
  'send /start.'
  'OpenCode service is active:'
  'OpenCode already installed:'
  'These tools are not installed:'
  'Program '\'''
  'Install OpenCode CLI'
  'Install systemd service'
  'Remove systemd service'
  'Install FFmpeg'
  'Downloading code from GitHub'
  'Checking system prerequisites'
  'Setting up OpenCode service'
  'Checking OpenCode account'
  'Building the bot (build)'
  'Bot configuration'
  'Step-by-step install'
  'Bot started successfully'
  'Bot built successfully'
  'Bot stopped'
  'Bot started'
  'Start the bot right now?'
  'Compatibility mode enabled'
  'Modern mode (Rich text) stays on'
  'OpenCode account connected'
  'No account connected.'
  'systemd service is running'
  'systemd service removed'
  'OpenCode installation failed.'
  'OpenCode service did not come up.'
  'FFmpeg installed'
  'Install OpenCode right here?'
  'Shall we start?'
  'Only a few values are needed. Enter keeps the default.'
  'Prerequisites ready'
  'Settings saved'
  'Invalid option.'
  'No log yet.'
  'Last 30 lines of log:'
  'Interactive terminal is not available.'
  'systemd is not available.'
  'Install the bot first.'
  'Install/build the bot first.'
  'Node.js did not run.'
  'wait for the log'
  'Restarted'
  'Installation complete!'
  'Quick start'
  'Settings'
  'Bot control'
  'Tools'
  'Full install & start'
  'Easy Installer'
  '<- Recommended'
  'Cancelled.'
  '● active'
  '● stopped'
  'Status:'
  'Token:'
  'Select:'
  'not installed'
  'Bot control'
  'Settings'
  'Tools'
  'Quick start'
  'Exit'
  'account login'
  'bot config'
  'installed and started'
  'Service'
  'Status'
  'Bot'
  'Logs'
  'Checking'
  ''
  ''
  ''
  ''
  ''
  '->'
  'Start'
  'Stop'
  'Restart'
)

_ui_text() {
  local s="$1" i
  if [[ $UI_EN == 1 ]]; then
    for i in "${!_UI_FA[@]}"; do
      s=${s//"${_UI_FA[$i]}"/"${_UI_EN[$i]}"}
    done
  fi
  printf '%s' "$s"
}

say()   { printf '%s\n' "$(_ui_text "$*")"; }
blank() { printf '\n'; }
title() { printf '\n%s%s%s\n' "${B}${CYN}" "$(_ui_text "$*")" "${R}"; }
step()  { printf '\n%s▸ %s%s\n' "${B}${BLU}" "$(_ui_text "$*")" "${R}"; }
ok()    { printf '  %s✔%s %s\n' "$GRN" "$R" "$(_ui_text "$*")"; }
warn()  { printf '  %s!%s %s\n' "$YEL" "$R" "$(_ui_text "$*")"; }
err()   { printf '  %s✖%s %s\n' "$RED" "$R" "$(_ui_text "$*")" >&2; }
dim()   { printf '  %s%s%s\n' "$D" "$(_ui_text "$*")" "$R"; }
kv()    { printf '  %s%-22s%s %s\n' "$D" "$1" "$R" "$(_ui_text "$2")"; }

banner() {
  blank
  printf '%s\n' "${B}${MAG}  ┌──────────────────────────────────────────────────────────${R}"
  _banner_bot="🤖  OpenCode Telegram Bot"
  [[ $UI_EN == 1 ]] && _banner_bot="OpenCode Telegram Bot"
  printf '  %s│%s  %s%s%s\n' "${B}${MAG}" "${R}" "${B}${WHT}" "$_banner_bot" "${R}"
  _banner_sub="نصب‌کننده آسان — Easy Installer"
  [[ $UI_EN == 1 ]] && _banner_sub="Easy Installer"
  printf '  %s│%s  %s%s%s\n' "${B}${MAG}" "${R}" "${D}" "$_banner_sub" "${R}"
  printf '%s\n' "${B}${MAG}  └──────────────────────────────────────────────────────────${R}"
}

die() { err "$*"; exit 1; }
need() { command -v "$1" >/dev/null 2>&1 || die "برنامه '$1' نصب نیست. با مدیر بسته سیستم نصبش کن و دوباره اجرا کن."; }

confirm() { # confirm "question" [default: y|n]
  local prompt=$1 def=${2:-y} answer
  if [[ $def == y ]]; then prompt="$prompt [Y/n] "; else prompt="$prompt [y/N] "; fi
  printf '%s' "$(_ui_text "$prompt")"
  IFS= read -r answer || answer=""
  answer=${answer:-$def}
  [[ $answer == [yY]* ]]
}

ask_var() { # ask_var "label" "default" VARNAME
  local prompt=$1 def=${2-} __out=$3 answer
  if [[ -n $def ]]; then printf '%s [%s]: ' "$(_ui_text "$prompt")" "$def"; else printf '%s: ' "$(_ui_text "$prompt")"; fi
  IFS= read -r answer || answer=""
  [[ -z $answer ]] && answer=$def
  printf -v "$__out" '%s' "$answer"
}

ask_secret() { # ask_secret "label" VARNAME
  local prompt=$1 __out=$2 answer
  printf '%s: ' "$(_ui_text "$prompt")"
  IFS= read -rs answer || answer=""
  printf '\n'
  printf -v "$__out" '%s' "$answer"
}

interactive() {
  if [[ ! -t 0 ]]; then
    [[ -r /dev/tty ]] || die 'این گزینه به ترمینال تعاملی نیاز دارد. از SSH با ترمینال اجرا کن.'
    exec </dev/tty || die 'ترمینال تعاملی در دسترس نیست.'
  fi
}

# ---------------------------------------------------------------- primitives
usage() {
  cat <<'EOF'
OpenCode Telegram Bot installer (Linux, run as the bot's OS user)

  no options                   Interactive menu (پیشنهادی)
  --easy                       One-step install: deps + OpenCode + login + config + service + start
  --install                    Install dependencies, build, and configure the bot
  --configure                  Configure required and optional variables
  --ai-env                     Edit OpenCode URL/auth, models and Git/deployment variables
  --build                      Build without changing settings or starting the bot
  --install-opencode [v1|v2]   Install OpenCode locally for this OS user (default v2)
  --install-media              Install optional FFmpeg/ffprobe (Debian/Ubuntu)
  --login [provider]           Open official OpenCode login; omit for provider picker
  --accounts                   List OpenCode credentials without exporting secrets
  --switch-account             Choose an active OpenCode V2 account
  --compat                     Toggle Rich text or Live updates for older Telegram clients
  --legacy                     Turn both off for older Telegram clients (e.g. 12.2.10)
  --service-install            Install and enable the systemd service (root)
  --service-remove             Disable and remove the systemd service (root)
  --start | --stop | --restart | --status | --logs
  --help
EOF
}

ensure_source() {
  if [[ -n ${source_dir:-} && -f $source_dir/scripts/install-config.mjs ]]; then return; fi
  source_dir="$base/source"
  if [[ ! -f $source_dir/scripts/install-config.mjs ]]; then
    [[ ! -e $source_dir ]] || die 'پوشه نصب ناقص است. آن را حذف کن و دوباره اجرا کن.'
    need git
    mkdir -p -- "$base"
    step "دریافت کد از GitHub"
    git clone --depth 1 -- "$REPO" "$source_dir"
  fi
  [[ -f $source_dir/scripts/install-config.mjs ]] || die 'این نسخه از نصب‌کننده کامل نیست.'
}

node_ok() {
  command -v node >/dev/null && node -e '
    const [major,minor]=process.versions.node.split(".").map(Number);
    process.exit((major===22 && minor>=14) || (major===23 && minor>=6) || major>=24 ? 0 : 1);'
}

ensure_node() {
  if node_ok && { [[ ${1:-} != npm ]] || command -v npm >/dev/null; }; then
    ok "Node.js $(node --version) آماده است"
    return
  fi
  need curl; need tar; need xz; need sha256sum
  local arch tmp name origin
  case $(uname -m) in
    x86_64) arch=x64;; aarch64|arm64) arch=arm64;; *) die 'معماری پشتیبانی نمی‌شود؛ Node.js را دستی نصب کن.';;
  esac
  name="node-v22.22.1-linux-$arch.tar.xz"
  origin=https://nodejs.org/dist/v22.22.1
  mkdir -p -- "$base"
  tmp=$(mktemp -d "$base/.node.XXXXXXXX")
  step "نصب Node.js (نسخه $name)"
  (
    trap 'rm -f -- "$tmp/$name" "$tmp/SHASUMS256.txt"; rmdir -- "$tmp" 2>/dev/null || true' EXIT
    cd -- "$tmp"
    curl -fsSLO "$origin/$name"
    curl -fsSLO "$origin/SHASUMS256.txt"
    grep -F "  $name" SHASUMS256.txt | sha256sum --check -
    mkdir -p -- "$base/node"
    tar -xJf "$name" --strip-components=1 --touch --no-same-owner --no-same-permissions -C "$base/node"
  )
  node_ok && command -v npm >/dev/null || die 'Node.js اجرا نشد.'
  ok "Node.js $(node --version) نصب شد"
}

build() {
  ensure_source
  ensure_node npm
  step "ساخت ربات (build)"
  (cd -- "$source_dir" && npm ci --include=dev --no-audit --no-fund && npm run build)
  ok 'ربات با موفقیت ساخته شد'
}

run_config() {
  ensure_source
  ensure_node
  node "$source_dir/scripts/install-config.mjs" "$@"
}

opencode_bin() {
  if [[ -x $base/opencode/bin/opencode ]]; then printf '%s' "$base/opencode/bin/opencode"
  elif command -v opencode >/dev/null; then command -v opencode
  fi
}

install_opencode() {
  ensure_node npm
  local version=${1:-v2} package bin
  case $version in
    v1) package=opencode-ai;; v2) package=@opencode/cli;; *) die 'فقط v1 یا v2 مجاز است.';;
  esac
  step "نصب OpenCode CLI ($version)"
  npm install --global --prefix "$base/opencode" "$package" --no-audit --no-fund
  bin=$base/opencode/bin/opencode
  [[ -x $bin ]] || die 'نصب OpenCode ناموفق بود.'
  ok "OpenCode $("$bin" --version 2>/dev/null || echo installed) نصب شد"
}

install_media() {
  if command -v ffmpeg >/dev/null && command -v ffprobe >/dev/null; then
    ok 'FFmpeg و ffprobe از قبل نصب هستند'
    return
  fi
  command -v apt-get >/dev/null || die 'FFmpeg را با مدیر بسته سیستم نصب کن.'
  if [[ $EUID = 0 ]]; then
    apt-get update && apt-get install -y ffmpeg
  else
    need sudo
    sudo apt-get update && sudo apt-get install -y ffmpeg
  fi
  ok 'FFmpeg نصب شد'
}

ensure_prereqs() {
  step "بررسی پیش‌نیازهای سیستم"
  local missing=() pkg
  for pkg in git curl tar xz sha256sum; do
    command -v "$pkg" >/dev/null 2>&1 || missing+=("$pkg")
  done
  if ((${#missing[@]})); then
    warn "این ابزارها نصب نیستند: ${missing[*]}"
    if command -v apt-get >/dev/null; then
      if [[ $EUID = 0 ]]; then
        apt-get update && apt-get install -y ca-certificates curl git xz-utils
      else
        need sudo
        sudo apt-get update && sudo apt-get install -y ca-certificates curl git xz-utils
      fi
    elif command -v dnf >/dev/null; then
      if [[ $EUID = 0 ]]; then dnf install -y ca-certificates curl git xz; else sudo dnf install -y ca-certificates curl git xz; fi
    elif command -v yum >/dev/null; then
      if [[ $EUID = 0 ]]; then yum install -y ca-certificates curl git xz; else sudo yum install -y ca-certificates curl git xz; fi
    else
      die 'مدیر بسته شناسایی نشد. git/curl/xz را دستی نصب کن.'
    fi
  fi
  ok 'پیش‌نیازها آماده‌اند'
}

# ---------------------------------------------------------------- OpenCode
ensure_opencode_service() {
  local bin password url state
  bin=$(opencode_bin)
  [[ -n $bin ]] || die 'OpenCode نصب نیست. اول گزینه نصب OpenCode را اجرا کن.'
  step "راه‌اندازی سرویس OpenCode"
  "$bin" service start >/dev/null 2>&1 || true
  url=$("$bin" service status 2>/dev/null | head -n1 || true)
  [[ -n $url ]] || die 'سرویس OpenCode بالا نیامد.'
  ok "سرویس OpenCode فعال است: $url"
  # V2 writes the generated password to its state file; the bot needs it in .env.
  state="${XDG_STATE_HOME:-$HOME/.local/state}/opencode/service.json"
  if [[ -r $state ]]; then
    password=$(node -e 'const fs=require("fs");try{const j=JSON.parse(fs.readFileSync(process.argv[1],"utf8"));process.stdout.write(j.password||"")}catch{}' "$state")
    if [[ -n $password ]]; then
      export EASY_OPENCODE_PASSWORD="$password"
      export EASY_OPENCODE_URL="$url"
    fi
  fi
}

ensure_auth() {
  local bin creds
  bin=$(opencode_bin)
  [[ -n $bin ]] || return 0
  step "بررسی حساب OpenCode"
  creds=$("$bin" auth list 2>/dev/null || true)
  if grep -qi 'stored' <<<"$creds"; then
    ok 'حساب OpenCode متصل است'
    return 0
  fi
  warn 'هیچ حسابی متصل نیست.'
  dim 'حالا منوی ورود OpenCode باز می‌شود. ارائه‌دهنده را انتخاب و مراحل را دنبال کن.'
  "$bin" auth login || warn 'ورود انجام نشد؛ بعداً از منو دوباره تلاش کن.'
}

# ---------------------------------------------------------------- bot control
bot() {
  ensure_source
  command -v node >/dev/null || ensure_node
  [[ -f $source_dir/dist/cli.js ]] || die 'اول ربات را نصب/ساخت کن.'
  (cd -- "$source_dir" && node dist/cli.js "$@")
}

bot_running() {
  [[ -f $source_dir/dist/cli.js ]] || return 1
  (cd -- "$source_dir" && node dist/cli.js status 2>/dev/null | grep -qi 'running')
}

systemd_active() {
  [[ -f $SERVICE_FILE ]] && command -v systemctl >/dev/null && systemctl is-active --quiet "$SERVICE_NAME" 2>/dev/null
}

latest_log() {
  local file latest=''
  for file in "$app_home"/logs/*.log; do
    [[ -f $file ]] || continue
    if [[ -z $latest || $file -nt $latest ]]; then latest=$file; fi
  done
  printf '%s' "$latest"
}

logs() {
  local file latest
  latest=$(latest_log)
  [[ -n $latest ]] || die 'هنوز لاگی وجود ندارد.'
  tail -n 80 -- "$latest"
}

bot_username() {
  local latest
  latest=$(latest_log)
  [[ -n $latest ]] || return 0
  grep -o 'Bot @[A-Za-z0-9_]* started' "$latest" 2>/dev/null | tail -n1 | awk '{print $2}'
}

wait_for_bot() {
  local i
  for i in $(seq 1 30); do
    if systemd_active || bot_running; then
      sleep 1
      return 0
    fi
    sleep 1
  done
  return 1
}

start_bot() {
  if [[ $EUID = 0 ]] && command -v systemctl >/dev/null && [[ -f $SERVICE_FILE ]]; then
    systemctl restart "$SERVICE_NAME"
    ok 'سرویس systemd اجرا شد'
  else
    bot stop >/dev/null 2>&1 || true
    bot start --daemon --mode installed
  fi
}

stop_bot() {
  if systemd_active; then
    systemctl stop "$SERVICE_NAME"
  else
    bot stop
  fi
  ok 'ربات متوقف شد'
}

# ---------------------------------------------------------------- systemd
install_service() {
  [[ $EUID = 0 ]] || die 'نصب سرویس systemd به دسترسی root نیاز دارد (با sudo اجرا کن).'
  command -v systemctl >/dev/null || die 'systemd در دسترس نیست.'
  ensure_source
  [[ -f $source_dir/dist/cli.js ]] || die 'اول ربات را نصب کن.'
  local node_bin
  node_bin=$(command -v node)
  step "نصب سرویس systemd"
  bot stop >/dev/null 2>&1 || true
  cat >"$SERVICE_FILE" <<EOF
[Unit]
Description=OpenCode Telegram Bot
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
User=$(id -un)
WorkingDirectory=$source_dir
Environment=OPENCODE_TELEGRAM_HOME=$app_home
Environment=PATH=$base/node/bin:$base/opencode/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
ExecStart=$node_bin $source_dir/dist/cli.js start --mode installed
Restart=on-failure
RestartSec=5
KillSignal=SIGTERM

[Install]
WantedBy=multi-user.target
EOF
  systemctl daemon-reload
  systemctl enable "$SERVICE_NAME" >/dev/null 2>&1
  systemctl restart "$SERVICE_NAME"
  ok "سرویس $SERVICE_NAME نصب و فعال شد"
}

remove_service() {
  [[ $EUID = 0 ]] || die 'حذف سرویس به دسترسی root نیاز دارد.'
  systemctl disable --now "$SERVICE_NAME" >/dev/null 2>&1 || true
  rm -f -- "$SERVICE_FILE"
  systemctl daemon-reload
  ok 'سرویس systemd حذف شد'
}

# ---------------------------------------------------------------- quick config
quick_config() {
  step "تنظیمات ربات"
  dim 'فقط چند مقدار لازم است. Enter یعنی مقدار پیشنهادی.'
  run_config quick
  ok 'تنظیمات ذخیره شد'
}

compat_ask() {
  local answer
  blank
  dim 'اگر تلگرامت قدیمی است و پیام‌ها را نشان نمی‌دهد، حالت سازگاری را روشن کن.'
  if confirm 'حالت سازگاری با تلگرام قدیمی فعال شود؟' n; then
    run_config legacy
    ok 'حالت سازگاری فعال شد'
  else
    ok 'حالت مدرن (Rich text) فعال می‌ماند'
  fi
}

# ---------------------------------------------------------------- easy install
easy_install() {
  interactive
  banner
  title "🚀 نصب کامل و یک‌مرحله‌ای"
  say 'این گزینه همه‌چیز را خودکار انجام می‌دهد:'
  say '  نصب پیش‌نیازها → Node.js → OpenCode → ورود حساب → تنظیم ربات → سرویس → اجرا'
  blank
  confirm 'شروع کنیم؟' y || { say 'لغو شد.'; return 0; }

  ensure_prereqs
  ensure_node npm
  ensure_source
  build

  if [[ -z $(opencode_bin) ]]; then
    install_opencode v2
  else
    ok "OpenCode موجود است: $("$(opencode_bin)" --version 2>/dev/null || echo installed)"
  fi

  ensure_auth
  ensure_opencode_service
  quick_config
  compat_ask

  if confirm 'نصب FFmpeg برای تحلیل ویدیو؟ (اختیاری)' n; then
    install_media
  fi

  if [[ $EUID = 0 ]] && command -v systemctl >/dev/null; then
    install_service
  else
    warn 'برای اجرای خودکار بعد از ریبوت، اسکریپت را با sudo اجرا کن یا از منو سرویس systemd را نصب کن.'
    start_bot
  fi

  step "بررسی نهایی"
  if wait_for_bot; then
    local uname
    uname=$(bot_username)
    ok 'ربات با موفقیت اجرا شد'
    blank
    if [[ $UI_EN == 1 ]]; then
      printf '%s%s\n' "${B}${GRN}" "Installation complete!" "${R}"
    else
    printf '%s%s\n' "${B}${GRN}" '  ╭──────────────────────────────────────────────╮'
    printf '  │  ✅ نصب کامل شد!                            │\n'
    printf '  ╰──────────────────────────────────────────────╯%s\n' "${R}"
    fi
    [[ -n $uname ]] && say "  در تلگرام به ${B}@${uname}${R} پیام /start بده."
    say "  وضعیت: ${B}${GRN}فعال${R}   |   لاگ‌ها: گزینه ۹ در منو"
  else
    warn 'ربات شروع شد ولی پیام آماده‌شدن در لاگ دیده نشد.'
    say '  ۳۰ خط آخر لاگ:'
    logs | tail -n 30
    return 1
  fi
}

# ---------------------------------------------------------------- old flows
configure() { interactive; run_config configure; }

install_bot() {
  interactive
  banner
  title "نصب مرحله‌به‌مرحله"
  build
  if ! command -v opencode >/dev/null; then
    if confirm 'OpenCode را همین‌جا نصب کنیم؟' y; then install_opencode v2; fi
  fi
  configure
  if confirm 'ربات همین حالا اجرا شود؟' y; then start_bot; fi
}

menu() {
  interactive
  banner
  set +e
  while true; do
    local status_line token_state oc_state
    if systemd_active || bot_running; then status_line="${GRN}$(_ui_text "● فعال")${R}"; else status_line="${RED}$(_ui_text "● متوقف")${R}"; fi
    if [[ -f $app_home/.env ]] && grep -q '^TELEGRAM_BOT_TOKEN=' "$app_home/.env" 2>/dev/null; then
      token_state="${GRN}✅${R}"
    else
      token_state="${YEL}—${R}"
    fi
    if command -v opencode >/dev/null; then oc_state=$(opencode --version 2>/dev/null || echo '?'); else oc_state="$(_ui_text "نصب نیست")"; fi

    blank
    printf -- "$(_ui_text '  %sوضعیت:%s  ربات %s   |   OpenCode: %s   |   توکن: %s\n')" "${B}${WHT}" "${R}" "$status_line" "$oc_state" "$token_state"
    blank
    printf '%s\n' "${D}────────────────────────────────────────────────────────────${R}"
    printf -- "$(_ui_text '  %s🚀 شروع سریع%s\n')" "${B}${GRN}" "${R}"
    printf -- "$(_ui_text '   %s1)%s نصب کامل و راه‌اندازی (تک‌مرحله‌ای)  %s← توصیه‌شده%s\n')" "${B}${GRN}" "${R}" "${D}" "${R}"
    blank
    printf -- "$(_ui_text '  %s⚙️  تنظیمات%s\n')" "${B}${CYN}" "${R}"
    printf -- "$(_ui_text '   %s2)%s تنظیم توکن و مشخصات ربات\n')" "${B}" "${R}"
    printf -- "$(_ui_text '   %s3)%s ورود / تغییر حساب OpenCode\n')" "${B}" "${R}"
    printf -- "$(_ui_text '   %s4)%s تنظیمات پیشرفته (.env کامل)\n')" "${B}" "${R}"
    printf -- "$(_ui_text '   %s5)%s حالت سازگاری تلگرام قدیمی\n')" "${B}" "${R}"
    blank
    printf -- "$(_ui_text '  %s🎛  کنترل ربات%s\n')" "${B}${YEL}" "${R}"
    printf -- "$(_ui_text '   %s6)%s شروع      %s7)%s توقف      %s8)%s ری‌استارت\n')" "${B}" "${R}" "${B}" "${R}" "${B}" "${R}"
    printf -- "$(_ui_text '   %s9)%s وضعیت     %s10)%s لاگ‌ها\n')" "${B}" "${R}" "${B}" "${R}"
    blank
    printf -- "$(_ui_text '  %s🧰 ابزار%s\n')" "${B}${MAG}" "${R}"
    printf -- "$(_ui_text '   %s11)%s نصب OpenCode CLI      %s12)%s نصب FFmpeg\n')" "${B}" "${R}" "${B}" "${R}"
    printf -- "$(_ui_text '   %s13)%s نصب سرویس systemd     %s14)%s حذف سرویس systemd\n')" "${B}" "${R}" "${B}" "${R}"
    blank
    printf -- "$(_ui_text '   %s0)%s خروج\n')" "${B}" "${R}"
    printf '%s\n' "${D}────────────────────────────────────────────────────────────${R}"

    local choice
    printf -- "$(_ui_text '  %sانتخاب:%s ')" "${B}${WHT}" "${R}"
    IFS= read -r choice || break
    case $choice in
      1)  (set -e; easy_install);;
      2)  (set -e; quick_config);;
      3)  (set -e; ensure_auth);;
      4)  (set -e; configure);;
      5)  (set -e; run_config compat);;
      6)  (set -e; start_bot; wait_for_bot && ok 'ربات فعال شد' || warn 'منتظر لاگ بمان');;
      7)  (set -e; stop_bot);;
      8)  (set -e; start_bot; ok 'ری‌استارت شد');;
      9)  (set -e; bot status);;
      10) (set -e; logs);;
      11) (set -e; install_opencode v2);;
      12) (set -e; install_media);;
      13) (set -e; install_service);;
      14) (set -e; remove_service);;
      0|q|Q|exit) break;;
      *) warn 'گزینه نامعتبر است.';;
    esac
  done
}

# ---------------------------------------------------------------- entrypoint
source_dir=''
if [[ -n ${BASH_SOURCE[0]:-} && -f ${BASH_SOURCE[0]} ]]; then
  source_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
fi

case ${1:---menu} in
  --help|-h) usage;;
  --menu) menu;;
  --easy) easy_install;;
  --install) install_bot;;
  --configure) configure;;
  --ai-env) interactive; run_config ai-env;;
  --build) build;;
  --install-opencode) install_opencode "${2:-v2}";;
  --install-media) install_media;;
  --login) interactive; run_config login "${2:-}";;
  --accounts) run_config accounts;;
  --switch-account) interactive; run_config switch;;
  --compat) interactive; run_config compat;;
  --legacy) run_config legacy;;
  --service-install) install_service;;
  --service-remove) remove_service;;
  --start) start_bot;;
  --stop) stop_bot;;
  --restart) start_bot;;
  --status) bot status;;
  --logs) logs;;
  *) usage >&2; exit 2;;
esac
