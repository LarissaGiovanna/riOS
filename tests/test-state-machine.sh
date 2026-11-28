#!/usr/bin/env bash
# =============================================================================
# tests/test-state-machine.sh — testa IDLE → PREPARING → RUNNING → IDLE
#
# Usa os mocks de adb e scrcpy no PATH; não precisa de celular nem de root.
# =============================================================================
set -euo pipefail

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
DAEMON="${ROOT}/runtime/rios-session"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/rios-test-sm.XXXXXX")"
PID=""
PASS=0
FAIL=0

cleanup() {
  if [[ -n "$PID" ]] && kill -0 "$PID" 2>/dev/null; then
    kill -TERM "$PID" 2>/dev/null || true
    sleep 0.3
    kill -KILL "$PID" 2>/dev/null || true
  fi
  rm -rf "$TMP"
}
trap cleanup EXIT

ok()   { PASS=$(( PASS + 1 )); printf '  ok   %s\n' "$*"; }
bad()  { FAIL=$(( FAIL + 1 )); printf '  FALHA %s\n' "$*"; }
check_contains() {
  local file="$1" pattern="$2" label="$3"
  if grep -q -- "$pattern" "$file" 2>/dev/null; then
    ok "$label"
  else
    bad "$label (não encontrado: $pattern)"
  fi
}
check_equals() {
  local expected="$1" actual="$2" label="$3"
  if [[ "$expected" == "$actual" ]]; then
    ok "$label"
  else
    bad "$label (esperado '$expected', obtido '$actual')"
  fi
}
# Verifica a ordem de dois padrões no arquivo de log.
check_order() {
  local first="$1" second="$2" label="$3" l1 l2
  l1="$(grep -n -m1 -- "$first" "$LOG" 2>/dev/null | cut -d: -f1 || true)"
  l2="$(grep -n -m1 -- "$second" "$LOG" 2>/dev/null | cut -d: -f1 || true)"
  if [[ -n "$l1" && -n "$l2" ]] && (( l1 < l2 )); then
    ok "$label"
  else
    bad "$label (ordem: '$first'=$l1, '$second'=$l2)"
  fi
}

printf 'test-state-machine\n'

mkdir -p "$TMP/log" "$TMP/run" "$TMP/adb"
export PATH="${ROOT}/tests/mock:${PATH}"
export MOCK_ADB_DIR="$TMP/adb"
export MOCK_ADB_LOG="$TMP/adb.log"
export MOCK_ADB_STATE_FILE="$TMP/device-state"
export MOCK_ADB_ANDROID=16
export MOCK_ADB_SDK=35
export MOCK_SCRCPY_LOG="$TMP/scrcpy.log"
export MOCK_SCRCPY_DURATION=30
export MOCK_SCRCPY_FAIL=0

echo "device" >"$TMP/device-state"

cat >"$TMP/config" <<'CFG'
METHOD=auto
RESOLUTION=1024x600
DPI=160
POLL_INTERVAL=1
ADB_TIMEOUT=2
BLACKOUT_TIMEOUT=1
CFG

LOG="$TMP/log/rios-session.log"
STATUS="$TMP/run/status"

# Sem --once: este cenário acompanha uma sessão viva e desconecta o cabo.
# O encerramento do --once é coberto no cenário 2.
RIOS_CONFIG="$TMP/config" \
RIOS_LOG_DIR="$TMP/log" \
RIOS_STATE_DIR="$TMP/run" \
  "$DAEMON" >"$TMP/daemon.out" 2>&1 &
PID=$!

# Espera o daemon entrar em RUNNING (máximo ~10 s).
for _ in $(seq 1 100); do
  grep -q 'estado=RUNNING' "$LOG" 2>/dev/null && break
  sleep 0.1
done
if grep -q 'estado=RUNNING' "$LOG" 2>/dev/null; then
  ok "daemon entrou em RUNNING"
else
  bad "daemon não entrou em RUNNING"
  cat "$LOG" 2>/dev/null || true
fi

# Confere o status publicado para a CLI.
if [[ -r "$STATUS" ]]; then
  check_contains "$STATUS" '^STATE=RUNNING$' "status com STATE=RUNNING"
  check_contains "$STATUS" '^METHOD=A$' "status com METHOD=A"
else
  bad "arquivo de status não foi criado"
fi

# Desconecta o celular e espera a limpeza.
echo "none" >"$TMP/device-state"
for _ in $(seq 1 100); do
  grep -q 'cleanup concluído' "$LOG" 2>/dev/null && break
  sleep 0.1
done
if grep -q 'cleanup concluído' "$LOG" 2>/dev/null; then
  ok "cleanup executado após o unplug"
else
  bad "cleanup não executado após o unplug"
fi

# O daemon segue no loop depois do cleanup; encerra por sinal (o ciclo --once
# não é o alvo aqui).
if kill -0 "$PID" 2>/dev/null; then
  kill -TERM "$PID" 2>/dev/null || true
fi
for _ in $(seq 1 100); do
  [[ -e "/proc/$PID" ]] || break
  [[ "$(awk '{print $3}' "/proc/$PID/stat" 2>/dev/null || true)" == "Z" ]] && break
  sleep 0.1
done
DAEMON_RC=0
wait "$PID" || DAEMON_RC=$?
PID=""
check_equals "0" "$DAEMON_RC" "daemon encerrou com código 0"

# Transições esperadas.
check_contains "$LOG" 'estado=IDLE' "estado IDLE registrado"
check_contains "$LOG" 'estado=PREPARING' "estado PREPARING registrado"
check_contains "$LOG" 'estado=RUNNING' "estado RUNNING registrado"
check_contains "$LOG" 'método A' "método A tentado"
check_order 'estado=IDLE' 'estado=PREPARING' "ordem IDLE → PREPARING"
check_order 'estado=PREPARING' 'estado=RUNNING' "ordem PREPARING → RUNNING"
check_order 'estado=RUNNING' 'cleanup concluído' "ordem RUNNING → cleanup"

# O scrcpy foi iniciado e encerrado pelo daemon.
check_contains "$TMP/scrcpy.log" 'START' "scrcpy iniciado"
check_contains "$TMP/scrcpy.log" 'TERM' "scrcpy encerrado no cleanup"

# Os três settings globais foram aplicados.
check_contains "$TMP/adb.log" 'enable_freeform_support' "setting enable_freeform_support aplicado"
check_contains "$TMP/adb.log" 'force_desktop_mode_on_external_displays' "setting force_desktop_mode aplicado"
check_contains "$TMP/adb.log" 'enable_non_resizable_multi_window' "setting enable_non_resizable aplicado"

# Aparelho já desbloqueado: nenhuma tentativa de destravar deve ser feita.
if grep -q -E 'dismiss-keyguard|input (swipe|keyevent 82)' "$TMP/adb.log" 2>/dev/null; then
  bad "aparelho desbloqueado recebeu comandos de desbloqueio"
else
  ok "aparelho desbloqueado não recebe comandos de desbloqueio"
fi

# O overlay é limpo no prepare (o unplug deixa o aparelho sem transporte para
# o cleanup falar com ele).
OVERLAY_DELETES="$(grep -c 'settings delete global overlay_display_devices' "$TMP/adb.log" 2>/dev/null || true)"
if [[ "${OVERLAY_DELETES:-0}" -ge 1 ]]; then
  ok "overlay_display_devices limpo no prepare"
else
  bad "nenhuma limpeza de overlay no prepare"
fi

# O daemon voltou a IDLE.
if [[ -r "$STATUS" ]]; then
  check_contains "$STATUS" '^STATE=IDLE$' "status final STATE=IDLE"
  check_contains "$STATUS" '^METHOD=$' "método limpo no status final"
else
  bad "status final ausente"
fi

# ---------------------------------------------------------------------------
# Cenário 2 (achado F4): --once encerra ao fim de um ciclo completo, em vez de
# ficar em monitor_session. O scrcpy dura 30 s e o celular PERMANECE conectado;
# se o --once ainda monitorasse a sessão, o daemon só sairia no timeout (20 s).
# ---------------------------------------------------------------------------
ONE_DIR="$TMP/once"
mkdir -p "$ONE_DIR/log" "$ONE_DIR/run" "$ONE_DIR/adb"
echo "device" >"$ONE_DIR/device-state"
cat >"$ONE_DIR/config" <<'CFG'
METHOD=auto
RESOLUTION=1024x600
DPI=160
POLL_INTERVAL=1
ADB_TIMEOUT=2
BLACKOUT_TIMEOUT=1
CFG

ONCE_RC=0
RIOS_CONFIG="$ONE_DIR/config" \
RIOS_LOG_DIR="$ONE_DIR/log" \
RIOS_STATE_DIR="$ONE_DIR/run" \
MOCK_ADB_DIR="$ONE_DIR/adb" \
MOCK_ADB_LOG="$ONE_DIR/adb.log" \
MOCK_ADB_STATE_FILE="$ONE_DIR/device-state" \
MOCK_ADB_ANDROID=16 \
MOCK_ADB_SDK=35 \
MOCK_SCRCPY_LOG="$ONE_DIR/scrcpy.log" \
MOCK_SCRCPY_COUNT_FILE="$ONE_DIR/scrcpy-count" \
MOCK_SCRCPY_DURATION=30 \
MOCK_SCRCPY_FAIL=0 \
  timeout 20 "$DAEMON" --once >"$ONE_DIR/daemon.out" 2>&1 || ONCE_RC=$?

check_equals "0" "$ONCE_RC" "--once encerrou sozinho depois de um ciclo"
check_contains "$ONE_DIR/log/rios-session.log" 'cleanup concluído' \
  "--once executou o cleanup antes de sair"
check_contains "$ONE_DIR/log/rios-session.log" 'modo --once: ciclo concluído' \
  "--once registrou o motivo do encerramento"
check_contains "$ONE_DIR/log/rios-session.log" '--once: ciclo concluído com a sessão aberta' \
  "--once saiu do monitor_session após confirmar a sessão"
check_contains "$ONE_DIR/scrcpy.log" 'TERM' \
  "--once encerrou o scrcpy ainda vivo no cleanup"
SCRCPY_RUNS="$(tr -dc '0-9' 2>/dev/null <"$ONE_DIR/scrcpy-count" || echo 0)"
check_equals "1" "${SCRCPY_RUNS:-0}" "--once não reabriu a sessão"
if [[ -r "$ONE_DIR/run/status" ]]; then
  check_contains "$ONE_DIR/run/status" '^STATE=IDLE$' "status final IDLE no modo --once"
else
  bad "status final ausente no modo --once"
fi

printf '\n%d ok, %d falha(s)\n' "$PASS" "$FAIL"
(( FAIL == 0 ))
