#!/usr/bin/env bash
# =============================================================================
# tests/test-build-image.sh — empacotamento do runtime na imagem (lacuna P3)
#
# Monta a árvore de runtime que o build instala na imagem em um diretório
# temporário, sem root e sem debootstrap, e confere:
#   - rios-session, rios-launch, tela de espera e /etc/rios/config nos caminhos
#     que o post-install/autostart esperam;
#   - o Exec=rios-session do autostart resolve dentro da árvore;
#   - atalho Alt+T (xbindkeys) é instalado;
#   - build-rios.sh copia runtime/etc/instaladores para o chroot e o
#     post-install.sh usa os mesmos instaladores.
# =============================================================================
set -euo pipefail

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
BUILD="${ROOT}/build/build-rios.sh"
POST_INSTALL="${ROOT}/build/post-install.sh"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/rios-test-build.XXXXXX")"
DEST="$TMP/root"
TARGET_USER="$(id -un)"
TARGET_HOME="$(getent passwd "$TARGET_USER" | cut -d: -f6)"
PASS=0
FAIL=0

cleanup() { rm -rf "$TMP"; }
trap cleanup EXIT

ok()  { PASS=$(( PASS + 1 )); printf '  ok   %s\n' "$*"; }
bad() { FAIL=$(( FAIL + 1 )); printf '  FALHA %s\n' "$*"; }

check_file() {
  local file="$1" label="$2"
  if [[ -f "$file" ]]; then ok "$label"; else bad "$label (não existe: $file)"; fi
}

check_exec() {
  local file="$1" label="$2"
  if [[ -x "$file" ]]; then ok "$label"; else bad "$label (não executável: $file)"; fi
}

check_contains() {
  local file="$1" pattern="$2" label="$3"
  if grep -q -- "$pattern" "$file" 2>/dev/null; then ok "$label"; else bad "$label (não encontrado: $pattern)"; fi
}

printf 'test-build-image\n'

# --- 1. O modo de teste do build monta a árvore de runtime -------------------
if bash "$BUILD" --stage-image "$DEST" --stage-user "$TARGET_USER" >"$TMP/stage.out" 2>&1; then
  ok "--stage-image termina com 0"
else
  bad "--stage-image falhou"
  cat "$TMP/stage.out" >&2 || true
fi

BIN="$DEST/usr/local/bin"
UNIT="$DEST${TARGET_HOME}/.config/systemd/user/rios-session.service"
AUTOSTART="$DEST${TARGET_HOME}/.config/autostart/rios.desktop"
XBINDAUTOSTART="$DEST${TARGET_HOME}/.config/autostart/xbindkeys.desktop"

check_exec "$BIN/rios-session" "rios-session instalado e executável"
check_exec "$BIN/rios-launch" "rios-launch instalado e executável"
check_exec "$BIN/rios-wait-screen/setup.sh" "tela de espera instalada"
check_file "$BIN/rios-wait-screen/rios-terminal.desktop" "atalho Terminal da tela de espera"
check_file "$BIN/rios-wait-screen/rios-restart.desktop" "atalho Reiniciar da tela de espera"
check_exec "$DEST/usr/local/lib/rios/wait-display.sh" "wait-display.sh instalado"
check_file "$DEST/etc/rios/config" "etc/rios/config instalado"
check_file "$UNIT" "unidade de usuário instalada"
check_contains "$UNIT" '^ExecStart=/usr/local/bin/rios-session' "unidade aponta para o binário instalado"

# --- 2. O Exec= do autostart existe na árvore da imagem ----------------------
check_file "$AUTOSTART" "autostart criado"
EXEC_LINE="$(sed -n 's/^Exec=//p' "$AUTOSTART" 2>/dev/null | head -n1)"
if [[ "$EXEC_LINE" == "rios-session" ]]; then
  ok "autostart usa Exec=rios-session"
else
  bad "autostart com Exec inesperado: '${EXEC_LINE}'"
fi
if [[ -x "$BIN/$EXEC_LINE" ]]; then
  ok "Exec= do autostart resolve em /usr/local/bin"
else
  bad "Exec= do autostart não resolve: $BIN/$EXEC_LINE"
fi

# O binário precisa estar em PATH para o Exec= do autostart (sem caminho
# absoluto) ser encontrado: /usr/local/bin está no PATH padrão.
case ":${PATH}:" in
  *:/usr/local/bin:*) ok "/usr/local/bin está no PATH padrão" ;;
  *) bad "/usr/local/bin fora do PATH" ;;
esac

# --- 3. Atalho Alt+T previsto no PLAN.md §9.3 --------------------------------
check_file "$XBINDAUTOSTART" "autostart do xbindkeys criado"
check_contains "$XBINDAUTOSTART" '^Exec=xbindkeys' "autostart inicia o xbindkeys"
check_file "$DEST${TARGET_HOME}/.xbindkeysrc" ".xbindkeysrc criado"
check_contains "$DEST${TARGET_HOME}/.xbindkeysrc" 'Alt+t' "Alt+T configurado"
check_contains "$DEST${TARGET_HOME}/.xbindkeysrc" 'x-terminal-emulator' "Alt+T abre o terminal"
check_contains "$POST_INSTALL" 'qterminal' "pacote qterminal previsto (x-terminal-emulator)"
check_file "$DEST${TARGET_HOME}/.config/lxqt/lxqt.conf" "LXQt sem compositor configurado"

# --- 4. O build copia o runtime e configura o chroot -------------------------
check_contains "$BUILD" 'install-runtime.sh' "build copia/usa o instalador do runtime"
check_contains "$BUILD" 'tmp/rios' "build prepara /tmp/rios no chroot"
check_contains "$POST_INSTALL" 'RIOS_SRC.*/scripts/install-runtime.sh' "post-install usa o instalador do runtime"
check_contains "$POST_INSTALL" 'RIOS_SRC.*/build/install-kiosk.sh' "post-install cria autostart/Alt+T"

if bash -n "$BUILD" 2>/dev/null; then ok "build-rios.sh com sintaxe válida"; else bad "build-rios.sh com erro de sintaxe"; fi
if bash -n "$POST_INSTALL" 2>/dev/null; then ok "post-install.sh com sintaxe válida"; else bad "post-install.sh com erro de sintaxe"; fi
if bash -n "${ROOT}/build/install-kiosk.sh" 2>/dev/null; then ok "install-kiosk.sh com sintaxe válida"; else bad "install-kiosk.sh com erro de sintaxe"; fi

printf '\n%d ok, %d falha(s)\n' "$PASS" "$FAIL"
(( FAIL == 0 ))
