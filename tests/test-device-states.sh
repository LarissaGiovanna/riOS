#!/usr/bin/env bash
# =============================================================================
# tests/test-device-states.sh — testa as mensagens da tela de espera
#
# Casos: sem aparelho, não autorizado, offline, bloqueado e adb ausente.
# Cada caso roda o daemon com --once, sem celular e sem root, usando o mock
# de adb em tests/mock/.
# =============================================================================
set -euo pipefail

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
DAEMON="${ROOT}/runtime/rios-session"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/rios-test-ds.XXXXXX")"
PASS=0
FAIL=0

cleanup() { rm -rf "$TMP"; }
trap cleanup EXIT

ok()  { PASS=$(( PASS + 1 )); printf '  ok   %s\n' "$*"; }
bad() { FAIL=$(( FAIL + 1 )); printf '  FALHA %s\n' "$*"; }
check_equals() {
  local expected="$1" actual="$2" label="$3"
  if [[ "$expected" == "$actual" ]]; then
    ok "$label"
  else
    bad "$label (esperado '$expected', obtido '$actual')"
  fi
}
check_contains() {
  local file="$1" pattern="$2" label="$3"
  if grep -q -- "$pattern" "$file" 2>/dev/null; then
    ok "$label"
  else
    bad "$label (não encontrado: $pattern)"
  fi
}

# Cria diretórios isolados para um caso.
setup_case() {
  local name="$1"
  SCENARIO_DIR="$TMP/$name"
  mkdir -p "$SCENARIO_DIR/log" "$SCENARIO_DIR/run" "$SCENARIO_DIR/adb" "$SCENARIO_DIR/empty"
  LOG="$SCENARIO_DIR/log/rios-session.log"
  STATUS="$SCENARIO_DIR/run/status"
  WAIT_MSG="$SCENARIO_DIR/run/wait-message"
  export MOCK_ADB_DIR="$SCENARIO_DIR/adb"
  export MOCK_ADB_LOG="$SCENARIO_DIR/adb.log"
  export MOCK_SCRCPY_LOG="$SCENARIO_DIR/scrcpy.log"
  export MOCK_SCRCPY_COUNT_FILE="$SCENARIO_DIR/scrcpy-count"
  unset MOCK_ADB_STATE_FILE MOCK_ADB_SEQUENCE MOCK_ADB_LOCKED MOCK_ADB_STATE
  cat >"$SCENARIO_DIR/config" <<'CFG'
METHOD=auto
RESOLUTION=1024x600
POLL_INTERVAL=1
ADB_TIMEOUT=2
BLACKOUT_TIMEOUT=1
CFG
}

# Roda o daemon uma vez com o ambiente do caso atual.
run_case() {
  local name="$1" expected="$2" rc=0
  local run_path="${DAEMON_PATH:-$PATH}"
  env PATH="$run_path" \
    RIOS_CONFIG="$SCENARIO_DIR/config" \
    RIOS_LOG_DIR="$SCENARIO_DIR/log" \
    RIOS_STATE_DIR="$SCENARIO_DIR/run" \
    RIOS_WAIT_SCREEN_DIR="$SCENARIO_DIR/empty" \
    "$DAEMON" --once >"$SCENARIO_DIR/daemon.out" 2>"$SCENARIO_DIR/daemon.err" || rc=$?

  check_equals "0" "$rc" "$name: daemon encerrou com código 0"
  check_contains "$WAIT_MSG" "$expected" "$name: mensagem na tela de espera"
  check_contains "$LOG" 'tela de espera' "$name: mensagem registrada no log"
  check_contains "$STATUS" '^STATE=IDLE$' "$name: status final STATE=IDLE"
  if [[ -s "${MOCK_SCRCPY_LOG:-}" ]]; then
    bad "$name: scrcpy não deveria ter sido iniciado"
  else
    ok "$name: scrcpy não foi iniciado"
  fi
}

printf 'test-device-states\n'

export PATH="${ROOT}/tests/mock:${PATH}"
export MOCK_ADB_ANDROID=16
export MOCK_ADB_SDK=35
export MOCK_SCRCPY_DURATION=30

# ---------------------------------------------------------------------------
# 1. Nenhum aparelho conectado.
# ---------------------------------------------------------------------------
setup_case none
export MOCK_ADB_STATE=none
run_case "sem aparelho" "Conecte o celular Samsung por USB"

# ---------------------------------------------------------------------------
# 2. Aparelho conectado, mas sem autorização da chave RSA.
# ---------------------------------------------------------------------------
setup_case unauthorized
export MOCK_ADB_STATE=unauthorized
run_case "não autorizado" "Autorize a depuração USB no celular"

# ---------------------------------------------------------------------------
# 3. Aparelho offline (cabo ruim ou adb travado).
# ---------------------------------------------------------------------------
setup_case offline
export MOCK_ADB_STATE=offline
run_case "offline" "Celular offline — reconecte o cabo USB"

# ---------------------------------------------------------------------------
# 4. Aparelho autorizado, mas com a tela bloqueada.
# ---------------------------------------------------------------------------
setup_case locked
export MOCK_ADB_STATE=device
export MOCK_ADB_LOCKED=1
run_case "bloqueado" "Desbloqueie o celular"

# ---------------------------------------------------------------------------
# 4b. Aparelho no One UI 9 / Android 17 (apenas isKeyguardShowing=true).
# ---------------------------------------------------------------------------
setup_case locked_oneui9
export MOCK_ADB_STATE=device
export MOCK_ADB_ONEUI9_LOCKED=1
run_case "bloqueado One UI 9" "Desbloqueie o celular"

# ---------------------------------------------------------------------------
# 4c. One UI 9 com dismiss-keyguard ineficaz: o daemon deve confirmar o
#     bloqueio, tentar dismiss/keyevent e destravar só quando o swipe muda o
#     dumpsys. Um adb-wrapper modela a transição (o mock não tem estado).
# ---------------------------------------------------------------------------
setup_case locked_oneui9_swipe
export MOCK_ADB_STATE=device
UNLOCK_DIR="$TMP/unlock-mock"
mkdir -p "$UNLOCK_DIR"
cat >"$UNLOCK_DIR/adb" <<'WRAP'
#!/usr/bin/env bash
# Simula o keyguard do One UI 9: `wm dismiss-keyguard` retorna 0 sem efeito;
# só `input swipe` destrava. Repassa todo o resto ao mock real.
state_file="${MOCK_KEYGUARD_STATE:?}"
if [[ " $* " == *" shell wm dismiss-keyguard "* ]]; then
  printf '%s adb %s\n' "$(date '+%H:%M:%S')" "$*" >>"${MOCK_ADB_LOG:-/dev/null}"
  exit 0
fi
if [[ " $* " == *" shell input swipe "* ]]; then
  printf '%s adb %s\n' "$(date '+%H:%M:%S')" "$*" >>"${MOCK_ADB_LOG:-/dev/null}"
  printf 'unlocked\n' >"$state_file"
  exit 0
fi
if [[ " $* " == *" shell input keyevent "* ]]; then
  printf '%s adb %s\n' "$(date '+%H:%M:%S')" "$*" >>"${MOCK_ADB_LOG:-/dev/null}"
  exit 0
fi
if [[ " $* " == *" shell dumpsys window "* ]]; then
  if [[ "$(cat "$state_file" 2>/dev/null)" == "unlocked" ]]; then
    export MOCK_ADB_LOCKED=0
    unset MOCK_ADB_ONEUI9_LOCKED
  else
    export MOCK_ADB_ONEUI9_LOCKED=1
  fi
fi
exec "${MOCK_ADB_REAL:?}" "$@"
WRAP
chmod +x "$UNLOCK_DIR/adb"
printf 'locked\n' >"$SCENARIO_DIR/keyguard"

SWIPE_RC=0
env PATH="$UNLOCK_DIR:$PATH" \
  RIOS_CONFIG="$SCENARIO_DIR/config" \
  RIOS_LOG_DIR="$SCENARIO_DIR/log" \
  RIOS_STATE_DIR="$SCENARIO_DIR/run" \
  RIOS_WAIT_SCREEN_DIR="$SCENARIO_DIR/empty" \
  MOCK_KEYGUARD_STATE="$SCENARIO_DIR/keyguard" \
  MOCK_ADB_REAL="$ROOT/tests/mock/adb" \
  "$DAEMON" --once >"$SCENARIO_DIR/daemon.out" 2>"$SCENARIO_DIR/daemon.err" || SWIPE_RC=$?

check_equals "0" "$SWIPE_RC" "swipe: daemon encerrou com código 0"
check_contains "$LOG" 'tentando desbloquear o aparelho' \
  "swipe: bloqueio confirmado antes de tentar destravar"
check_contains "$LOG" 'keyguard dispensado por input swipe' \
  "swipe: desbloqueio só foi aceito depois do swipe"
check_contains "$SCENARIO_DIR/adb.log" 'wm dismiss-keyguard' \
  "swipe: dismiss-keyguard foi tentado"
check_contains "$SCENARIO_DIR/adb.log" 'input keyevent 82' \
  "swipe: keyevent 82 foi tentado como alternativa"
check_contains "$SCENARIO_DIR/adb.log" 'input swipe' \
  "swipe: input swipe foi tentado por último"
DISMISS_LINE="$(grep -n -m1 'wm dismiss-keyguard' "$SCENARIO_DIR/adb.log" 2>/dev/null | cut -d: -f1 || true)"
SWIPE_LINE="$(grep -n -m1 'input swipe' "$SCENARIO_DIR/adb.log" 2>/dev/null | cut -d: -f1 || true)"
if [[ -n "$DISMISS_LINE" && -n "$SWIPE_LINE" ]] && (( DISMISS_LINE < SWIPE_LINE )); then
  ok "swipe: ordem dismiss → keyevent → swipe"
else
  bad "swipe: ordem das tentativas (dismiss=$DISMISS_LINE, swipe=$SWIPE_LINE)"
fi
if [[ -s "$SCENARIO_DIR/scrcpy.log" ]]; then
  ok "swipe: sessão aberta após o desbloqueio"
else
  bad "swipe: sessão não foi aberta após o desbloqueio"
fi
check_contains "$STATUS" '^STATE=IDLE$' "swipe: status final STATE=IDLE"

# ---------------------------------------------------------------------------
# 5. adb ausente do PATH (sandbox mínima, sem o mock).
# ---------------------------------------------------------------------------
setup_case noadb
export MOCK_ADB_STATE=none
SANDBOX="$SCENARIO_DIR/sandbox"
mkdir -p "$SANDBOX"
for tool in bash env date mkdir mv rm stat dirname sleep cat; do
  src="$(command -v "$tool" 2>/dev/null || true)"
  [[ -n "$src" ]] && ln -sf "$src" "$SANDBOX/$tool"
done
SAVED_PATH="$PATH"
DAEMON_PATH="$SANDBOX"
run_case "adb ausente" "adb não encontrado"
unset DAEMON_PATH
export PATH="$SAVED_PATH"

printf '\n%d ok, %d falha(s)\n' "$PASS" "$FAIL"
(( FAIL == 0 ))
