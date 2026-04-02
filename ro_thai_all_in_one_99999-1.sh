#!/usr/bin/env bash
set -Eeuo pipefail

# rAthena Thai all-in-one installer/patcher/builder
# Usage:
#   chmod +x /root/ro_thai_all_in_one.sh
#   ZIP_PATH=/root/rathenaThailand-thai_master.zip VPS_IP=103.82.249.31 /root/ro_thai_all_in_one.sh
# Optional env vars:
#   INSTALL_DIR=/root/rathena
#   BUILD_DIR=/root/rathena/build
#   DB_NAME=ragnarok
#   DB_USER=ro
#   DB_PASS=123456
#   DB_ROOT_PASS=
#   DB_HOST=127.0.0.1
#   DB_PORT=3306
#   ADMIN_USER=admin
#   MAKE_JOBS=1
#   ENABLE_NPCTH=1
#   BASE_EXP_RATE=1000 JOB_EXP_RATE=1000 ITEM_RATE_COMMON=200 ITEM_RATE_CARD=50 ZENY_FROM_MOBS=300
#   START_AFTER_BUILD=0
#   RESET_DB=1

ZIP_PATH="${ZIP_PATH:-/root/rathenaThailand-thai_master.zip}"
INSTALL_DIR="${INSTALL_DIR:-/root/rathena}"
BUILD_DIR="${BUILD_DIR:-$INSTALL_DIR/build}"
DB_NAME="${DB_NAME:-ragnarok}"
DB_USER="${DB_USER:-ro}"
DB_PASS="${DB_PASS:-123456}"
DB_ROOT_PASS="${DB_ROOT_PASS:-}"
DB_HOST="${DB_HOST:-127.0.0.1}"
DB_PORT="${DB_PORT:-3306}"
VPS_IP="${VPS_IP:-103.82.249.31}"
ADMIN_USER="${ADMIN_USER:-admin}"
MAKE_JOBS="${MAKE_JOBS:-1}"
ENABLE_NPCTH="${ENABLE_NPCTH:-1}"
RESET_DB="${RESET_DB:-1}"
START_AFTER_BUILD="${START_AFTER_BUILD:-0}"

BASE_EXP_RATE="${BASE_EXP_RATE:-99999}"
JOB_EXP_RATE="${JOB_EXP_RATE:-99999}"
ITEM_RATE_COMMON="${ITEM_RATE_COMMON:-999}"
ITEM_RATE_COMMON_BOSS="${ITEM_RATE_COMMON_BOSS:-999}"
ITEM_RATE_HEAL="${ITEM_RATE_HEAL:-999}"
ITEM_RATE_USE="${ITEM_RATE_USE:-999}"
ITEM_RATE_EQUIP="${ITEM_RATE_EQUIP:-999}"
ITEM_RATE_EQUIP_BOSS="${ITEM_RATE_EQUIP_BOSS:-999}"
ITEM_RATE_CARD="${ITEM_RATE_CARD:-99}"
ITEM_RATE_CARD_BOSS="${ITEM_RATE_CARD_BOSS:-99}"
ZENY_FROM_MOBS="${ZENY_FROM_MOBS:-300}"
START_ZENY="${START_ZENY:-5000000}"

log(){ printf '\n==> %s\n' "$*"; }
warn(){ printf '\n[WARN] %s\n' "$*"; }
fail(){ printf '\n[ERROR] %s\n' "$*"; exit 1; }

[ "$(id -u)" -eq 0 ] || fail "Run as root"
[ -f "$ZIP_PATH" ] || fail "ZIP_PATH not found: $ZIP_PATH"
export DEBIAN_FRONTEND=noninteractive

MYSQL_ROOT=(mysql)
if [ -n "$DB_ROOT_PASS" ]; then
  MYSQL_ROOT=(mysql -uroot -p"$DB_ROOT_PASS")
fi

backup_file() {
  local f="$1"
  [ -f "$f" ] || return 0
  cp -an "$f" "$f.bak.$(date +%Y%m%d_%H%M%S)" || true
}

set_kv() {
  local file="$1" key="$2" value="$3"
  if grep -Eq "^[[:space:]]*${key}:" "$file"; then
    sed -i -E "s|^[[:space:]]*${key}:.*|${key}: ${value}|" "$file"
  else
    printf '\n%s: %s\n' "$key" "$value" >> "$file"
  fi
}

sql_import_if_exists() {
  local f="$1"
  if [ -f "$f" ]; then
    log "Import $(basename "$f")"
    mysql -u"$DB_USER" -p"$DB_PASS" "$DB_NAME" < "$f" || warn "Import failed: $f"
  fi
}

log "Install required packages"
apt-get update
apt-get install -y \
  unzip zip curl wget git nano ca-certificates \
  build-essential cmake ninja-build pkg-config \
  mariadb-server mariadb-client libmariadb-dev \
  zlib1g-dev libpcre3-dev libyaml-cpp-dev

log "Ensure MariaDB is running"
systemctl enable mariadb >/dev/null 2>&1 || true
systemctl restart mariadb

log "Recreate source directory"
rm -rf "$INSTALL_DIR" /tmp/rathena_unzip_$$
mkdir -p "$INSTALL_DIR" /tmp/rathena_unzip_$$
unzip -q "$ZIP_PATH" -d /tmp/rathena_unzip_$$
ROOT_DIR="$(find /tmp/rathena_unzip_$$ -mindepth 1 -maxdepth 1 -type d | head -n 1)"
[ -n "$ROOT_DIR" ] || fail "Could not detect extracted root directory"
cp -a "$ROOT_DIR"/. "$INSTALL_DIR"/
rm -rf /tmp/rathena_unzip_$$

log "Verify rapidyaml dependency"
[ -f "$INSTALL_DIR/3rdparty/rapidyaml/ext/c4core/cmake/c4Project.cmake" ] || fail "Missing c4Project.cmake after unzip"

log "Prepare database"
if [ "$RESET_DB" = "1" ]; then
  "${MYSQL_ROOT[@]}" -e "DROP DATABASE IF EXISTS \\`$DB_NAME\\`;"
fi
"${MYSQL_ROOT[@]}" <<SQL
CREATE DATABASE IF NOT EXISTS \`$DB_NAME\` CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
CREATE USER IF NOT EXISTS '$DB_USER'@'localhost' IDENTIFIED BY '$DB_PASS';
CREATE USER IF NOT EXISTS '$DB_USER'@'127.0.0.1' IDENTIFIED BY '$DB_PASS';
GRANT ALL PRIVILEGES ON \`$DB_NAME\`.* TO '$DB_USER'@'localhost';
GRANT ALL PRIVILEGES ON \`$DB_NAME\`.* TO '$DB_USER'@'127.0.0.1';
FLUSH PRIVILEGES;
SQL

log "Import SQL files"
sql_import_if_exists "$INSTALL_DIR/sql-files/main.sql"
sql_import_if_exists "$INSTALL_DIR/sql-files/logs.sql"
sql_import_if_exists "$INSTALL_DIR/sql-files/web.sql"
sql_import_if_exists "$INSTALL_DIR/sql-files/roulette_default_data.sql"

CHAR_CONF="$INSTALL_DIR/conf/char_athena.conf"
MAP_CONF="$INSTALL_DIR/conf/map_athena.conf"
LOGIN_CONF="$INSTALL_DIR/conf/login_athena.conf"
INTER_CONF="$INSTALL_DIR/conf/inter_athena.conf"
RATES_CONF="$INSTALL_DIR/conf/battle/rates.conf"
PLAYER_CONF="$INSTALL_DIR/conf/battle/player.conf"
NPCS_CUSTOM_CONF="$INSTALL_DIR/conf/npcs_custom.conf"

for f in "$CHAR_CONF" "$MAP_CONF" "$LOGIN_CONF" "$INTER_CONF" "$RATES_CONF" "$NPCS_CUSTOM_CONF"; do
  [ -f "$f" ] || fail "Missing required config: $f"
  backup_file "$f"
done
[ -f "$PLAYER_CONF" ] && backup_file "$PLAYER_CONF"

log "Patch char_athena.conf"
set_kv "$CHAR_CONF" "login_ip" "127.0.0.1"
set_kv "$CHAR_CONF" "char_ip" "$VPS_IP"
set_kv "$CHAR_CONF" "char_port" "6121"

log "Patch map_athena.conf"
set_kv "$MAP_CONF" "char_ip" "127.0.0.1"
set_kv "$MAP_CONF" "map_ip" "$VPS_IP"
set_kv "$MAP_CONF" "map_port" "5121"

log "Patch login_athena.conf"
set_kv "$LOGIN_CONF" "bind_ip" "0.0.0.0"
set_kv "$LOGIN_CONF" "login_port" "6900"
set_kv "$LOGIN_CONF" "new_account" "no"

log "Patch inter_athena.conf"
for kv in \
  "ipban_db_ip:$DB_HOST" "ipban_db_port:$DB_PORT" "ipban_db_id:$DB_USER" "ipban_db_pw:$DB_PASS" "ipban_db_db:$DB_NAME" \
  "log_db_ip:$DB_HOST" "log_db_port:$DB_PORT" "log_db_id:$DB_USER" "log_db_pw:$DB_PASS" "log_db_db:$DB_NAME" \
  "db_hostname:$DB_HOST" "db_port:$DB_PORT" "db_username:$DB_USER" "db_password:$DB_PASS" "db_database:$DB_NAME"; do
  set_kv "$INTER_CONF" "${kv%%:*}" "${kv#*:}"
done

log "Patch rates.conf"
for kv in \
  "base_exp_rate:$BASE_EXP_RATE" "job_exp_rate:$JOB_EXP_RATE" \
  "item_rate_common:$ITEM_RATE_COMMON" "item_rate_common_boss:$ITEM_RATE_COMMON_BOSS" \
  "item_rate_heal:$ITEM_RATE_HEAL" "item_rate_use:$ITEM_RATE_USE" \
  "item_rate_equip:$ITEM_RATE_EQUIP" "item_rate_equip_boss:$ITEM_RATE_EQUIP_BOSS" \
  "item_rate_card:$ITEM_RATE_CARD" "item_rate_card_boss:$ITEM_RATE_CARD_BOSS" \
  "zeny_from_mobs:$ZENY_FROM_MOBS"; do
  set_kv "$RATES_CONF" "${kv%%:*}" "${kv#*:}"
done

log "Patch player.conf if supported"
if [ -f "$PLAYER_CONF" ] && grep -Eq '^[[:space:]]*start_zeny:' "$PLAYER_CONF"; then
  set_kv "$PLAYER_CONF" "start_zeny" "$START_ZENY"
fi

log "Enable Thai NPC pack"
if [ "$ENABLE_NPCTH" = "1" ] && [ -d "$INSTALL_DIR/npcTH" ]; then
  # First try Thai override files if repo includes them
  if [ -f "$INSTALL_DIR/npcTH/scripts_athena.conf" ] && [ -d "$INSTALL_DIR/npc" ]; then
    cp "$INSTALL_DIR/npcTH/scripts_athena.conf" "$INSTALL_DIR/npc/scripts_athena.conf"
    for extra in scripts_custom.conf scripts_guild.conf scripts_jobs.conf scripts_mapflags.conf scripts_monsters.conf scripts_test.conf scripts_warps.conf; do
      [ -f "$INSTALL_DIR/npcTH/$extra" ] && cp "$INSTALL_DIR/npcTH/$extra" "$INSTALL_DIR/npc/$extra"
    done
    [ -f "$INSTALL_DIR/npcTH/barters.yml" ] && cp "$INSTALL_DIR/npcTH/barters.yml" "$INSTALL_DIR/npc/barters.yml"
    echo "Applied npcTH override files into npc/"
  fi

  NPC_TH_FILE=""
  for candidate in \
    "$INSTALL_DIR/npcTH/npc_th.conf" \
    "$INSTALL_DIR/npcTH/custom.conf" \
    "$INSTALL_DIR/npcTH/scripts_main.conf" \
    "$INSTALL_DIR/npcTH/npcs.conf"; do
    if [ -f "$candidate" ]; then
      NPC_TH_FILE="${candidate#$INSTALL_DIR/}"
      break
    fi
  done
  if [ -z "$NPC_TH_FILE" ]; then
    NPC_TH_FILE="$(find "$INSTALL_DIR/npcTH" -maxdepth 2 -type f \( -name '*.conf' -o -name '*.txt' \) | head -n 1 | sed "s|^$INSTALL_DIR/||")" || true
  fi
  if [ -n "$NPC_TH_FILE" ]; then
    grep -Fq "npc: $NPC_TH_FILE" "$NPCS_CUSTOM_CONF" || printf '\nnpc: %s\n' "$NPC_TH_FILE" >> "$NPCS_CUSTOM_CONF"
    echo "Enabled: npc: $NPC_TH_FILE"
  else
    warn "npcTH exists but no entry .conf/.txt file found"
  fi
else
  warn "npcTH disabled or not found"
fi

log "Set GM group for admin account"
if mysql -u"$DB_USER" -p"$DB_PASS" -e "USE \\`$DB_NAME\\`; SELECT 1;" >/dev/null 2>&1; then
  mysql -u"$DB_USER" -p"$DB_PASS" -e "USE \\`$DB_NAME\\`; UPDATE login SET group_id = 99 WHERE userid = '$ADMIN_USER';" || warn "Could not set GM group"
else
  warn "Cannot connect with DB app credentials, skipped GM update"
fi

log "Configure build"
rm -rf "$BUILD_DIR"
mkdir -p "$BUILD_DIR"
cd "$BUILD_DIR"
cmake .. -G Ninja -DCMAKE_BUILD_TYPE=Release

log "Build rAthena"
ninja -j "$MAKE_JOBS"

log "Create helper start script"
cat > "$INSTALL_DIR/start_thai_server.sh" <<START
#!/usr/bin/env bash
set -e
cd "$BUILD_DIR"
./login-server &
sleep 2
./char-server &
sleep 2
./map-server
START
chmod +x "$INSTALL_DIR/start_thai_server.sh"

log "Summary"
printf 'ZIP_PATH=%s\n' "$ZIP_PATH"
printf 'INSTALL_DIR=%s\n' "$INSTALL_DIR"
printf 'BUILD_DIR=%s\n' "$BUILD_DIR"
printf 'VPS_IP=%s\n' "$VPS_IP"
printf 'DB=%s@%s:%s/%s\n' "$DB_USER" "$DB_HOST" "$DB_PORT" "$DB_NAME"
printf 'ADMIN_USER=%s\n' "$ADMIN_USER"

echo
echo "Config snapshot:"
grep -E '^(login_ip|char_ip|char_port):' "$CHAR_CONF" || true
grep -E '^(char_ip|map_ip|map_port):' "$MAP_CONF" || true
grep -E '^(bind_ip|login_port|new_account):' "$LOGIN_CONF" || true
grep -E '^(db_hostname|db_port|db_username|db_password|db_database):' "$INTER_CONF" || true
grep -E '^(base_exp_rate|job_exp_rate|item_rate_common|item_rate_card|zeny_from_mobs):' "$RATES_CONF" || true

echo
echo "Done. Run servers with:"
echo "  cd $BUILD_DIR && ./login-server"
echo "  cd $BUILD_DIR && ./char-server"
echo "  cd $BUILD_DIR && ./map-server"
echo "or helper:"
echo "  $INSTALL_DIR/start_thai_server.sh"

if [ "$START_AFTER_BUILD" = "1" ]; then
  log "Starting servers now"
  exec "$INSTALL_DIR/start_thai_server.sh"
fi
