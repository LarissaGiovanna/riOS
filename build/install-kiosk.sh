#!/usr/bin/env bash
# =============================================================================
# riOS — instala a área de trabalho do kiosk para um usuário
#
# Cria, no home do usuário alvo:
#   - .config/autostart/rios.desktop      → Exec=rios-session
#   - .config/autostart/xbindkeys.desktop → atalhos globais
#   - .xbindkeysrc                        → Alt+T abre o terminal de manutenção
#   - .config/lxqt/lxqt.conf              → LXQt sem compositor (economia no C-60)
#
# Usado por build/post-install.sh dentro do chroot e pelo modo de teste de
# build/build-rios.sh (--stage-image), que monta a árvore em um diretório
# temporário sem root.
#
# Uso:
#   build/install-kiosk.sh --user dex
#   build/install-kiosk.sh --user dex --destdir /tmp/imagem
#   build/install-kiosk.sh --home /home/dex [--user dex]
# =============================================================================
set -euo pipefail

TARGET_USER=""
TARGET_HOME=""
DESTDIR=""

info() { printf '%s\n' "$*"; }
erro() { printf 'erro: %s\n' "$*" >&2; exit 1; }

uso() {
  cat <<'FIM'
install-kiosk.sh — instala autostart, atalhos e config do LXQt do kiosk

Uso:
  build/install-kiosk.sh [--user NOME] [--home DIR] [--destdir DIR]

Opções:
  --user NOME     usuário da sessão gráfica (home via getent passwd)
  --home DIR      home explícito (sobrepõe o home do usuário)
  --destdir DIR   instala sob DIR (para testes; não mexe no sistema)
  -h, --help      mostra esta ajuda
FIM
}

while [ "$#" -gt 0 ]; do
  case "$1" in
    --user)
      [ "$#" -ge 2 ] || erro "--user exige um nome"
      TARGET_USER="$2"
      shift 2
      ;;
    --user=*)
      TARGET_USER="${1#*=}"
      shift
      ;;
    --home)
      [ "$#" -ge 2 ] || erro "--home exige um caminho"
      TARGET_HOME="$2"
      shift 2
      ;;
    --home=*)
      TARGET_HOME="${1#*=}"
      shift
      ;;
    --destdir)
      [ "$#" -ge 2 ] || erro "--destdir exige um caminho"
      DESTDIR="${2%/}"
      shift 2
      ;;
    --destdir=*)
      DESTDIR="${1#*=}"
      DESTDIR="${DESTDIR%/}"
      shift
      ;;
    -h|--help)
      uso
      exit 0
      ;;
    *)
      erro "opção desconhecida: $1"
      ;;
  esac
done

if [ -n "$TARGET_USER" ]; then
  getent passwd "$TARGET_USER" >/dev/null 2>&1 || erro "usuário não existe: $TARGET_USER"
fi

if [ -z "$TARGET_HOME" ]; then
  [ -n "$TARGET_USER" ] || erro "informe --user ou --home"
  TARGET_HOME="$(getent passwd "$TARGET_USER" | cut -d: -f6)"
fi
[ -n "$TARGET_HOME" ] || erro "home vazio para o usuário alvo"

HOME_DIR="${DESTDIR}${TARGET_HOME}"
[ -n "$HOME_DIR" ] || erro "não foi possível resolver o home do alvo"

AUTOSTART_DIR="${HOME_DIR}/.config/autostart"
LXQT_DIR="${HOME_DIR}/.config/lxqt"

mkdir -p "$AUTOSTART_DIR" "$LXQT_DIR"

# ------------------------------------------------------------------------------
# Autostart do kiosk. Exec=rios-session é o binário que
# scripts/install-runtime.sh instala em /usr/local/bin.
# ------------------------------------------------------------------------------
cat >"${AUTOSTART_DIR}/rios.desktop" <<'EOF'
[Desktop Entry]
Type=Application
Name=riOS Session
Comment=Kiosk riOS DeX Client
Exec=rios-session
Terminal=false
Hidden=false
NoDisplay=false
X-GNOME-Autostart-enabled=true
EOF

# ------------------------------------------------------------------------------
# Atalhos globais. xbindkeys já é instalado pelo post-install; o PLAN.md §9.3
# prevê Alt+T → terminal de manutenção. Lê o arquivo a cada início de sessão.
# ------------------------------------------------------------------------------
cat >"${AUTOSTART_DIR}/xbindkeys.desktop" <<'EOF'
[Desktop Entry]
Type=Application
Name=riOS — atalhos globais
Comment=Atalho Alt+T para o terminal de manutenção
Exec=xbindkeys
Terminal=false
Hidden=false
NoDisplay=true
X-GNOME-Autostart-enabled=true
EOF

cat >"${HOME_DIR}/.xbindkeysrc" <<'EOF'
# riOS — atalhos globais (xbindkeys)
# Alt+T abre o terminal de manutenção. O DeX do celular pode capturar o
# teclado quando a janela do scrcpy está em foco; o Ctrl+Alt+F2 continua
# disponível como saída de emergência.
"sh -c 'x-terminal-emulator || lxterminal || xterm'"
    Alt+t
EOF

# ------------------------------------------------------------------------------
# LXQt sem compositor (economia de CPU/RAM na APU C-60).
# ------------------------------------------------------------------------------
cat >"${LXQT_DIR}/lxqt.conf" <<'EOF'
[General]
__userfile__=true

[Compositor]
enabled=false
EOF

if [ -z "$DESTDIR" ] && [ "$(id -u)" -eq 0 ] && [ -n "$TARGET_USER" ]; then
  chown -R "$TARGET_USER:" "${HOME_DIR}/.config" "${HOME_DIR}/.xbindkeysrc"
fi

info "autostart, atalhos (Alt+T) e LXQt configurados em ${HOME_DIR}"
