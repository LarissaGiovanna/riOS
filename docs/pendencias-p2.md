# riOS — O que ainda falta na frente P2

Resumo curto das lacunas depois da revisão do daemon/CLI (ver
[`revisao-p2.md`](revisao-p2.md)). A suíte passa com adb/scrcpy simulados
(307 casos), inclusive na VM Debian 13, mas isso **não** equivale a validar no
aparelho real.

---

## 1. O que já está pronto

- `runtime/rios-session` e `runtime/rios-launch` revisados e corrigidos.
- Fallbacks A/B/C exercitados (A→B, A e B→C, e falha total).
- Máquina de estados, hotplug simulado, config e CLI cobertos por teste.
- Validação repetida no alvo **Debian 13 (VM)**: suíte inteira, CLI em modo
  direto e `scrcpy` 5.0 real (flags aceitas; sem Galaxy não há imagem).
- Serviço systemd **de usuário**: unidade, espera pela sessão X, instalador
  idempotente e CLI reconhecendo `systemctl --user`/`journalctl --user`.
  Instalado e confirmado após reboot na VM Debian 13: serviço habilitado/ativo,
  tela de espera em `IDLE` e `rios-launch status` com `ativo (usuário)`.
- `--max-cycles` encerra sem aparelho; `status` mostra resolução/init da
  sessão; parser da CLI ignora ruído do `adb`.
- `docs/OPERATOR.md`, `docs/TROUBLESHOOTING.md` e `docs/revisao-p2.md`.
- **Empacotamento P3 do runtime na imagem**: `build/build-rios.sh` copia
  `runtime/`, `etc/rios/` e os instaladores para o chroot; `build/post-install.sh`
  roda `scripts/install-runtime.sh --user dex --no-enable` (binários em
  `/usr/local/bin`, `wait-display.sh` em `/usr/local/lib/rios`, tela de espera em
  `/usr/local/bin/rios-wait-screen/` e config em `/etc/rios/config`) e
  `build/install-kiosk.sh` (autostart `Exec=rios-session`, atalho **Alt+T** via
  xbindkeys e LXQt sem compositor). Coberto por `tests/test-build-image.sh`,
  que monta a árvore em diretório temporário sem root.
- Commits da M1-02 enviados para `origin/M1-02`.

---

## 2. Lacunas de validação (dependem do Galaxy)

| Item | Por que falta | Quem / onde |
|---|---|---|
| T3 — detecção, autorização e tela bloqueada | `dumpsys window` real varia por One UI | Larissa + Galaxy |
| T4 — DeX em display virtual | Confirmar `--new-display` e barra de tarefas no S24 | Larissa + Galaxy |
| T5 — teclado ABNT2 e trackpad | Só o hardware real prova | Larissa + Galaxy |
| T6/T7 — hotplug e fallback reais | Unplug físico e falha real de método | Larissa + Galaxy (T7 automatizado rodou na VM Debian) |
| T11/T12 — latência, FPS, CPU, RAM, energia | Exige medição no netbook | bancada |
| T14 — sessão longa / estabilidade | Exige tempo de uso real | bancada |

Roteiro detalhado em [`revisao-p2.md`](revisao-p2.md) §5 e matriz em
[`../tests/PENDING-HARDWARE.md`](../tests/PENDING-HARDWARE.md).

---

## 3. Lacunas de código e empacotamento

1. ~~**Instalação do runtime na imagem (P3).**~~ **Resolvido no build.**
   `build/build-rios.sh` agora copia `runtime/`, `etc/rios/` e os instaladores
   para `/tmp/rios` no chroot, e `build/post-install.sh` instala tudo com
   `scripts/install-runtime.sh --user dex --no-enable`. O `Exec=rios-session`
   do autostart aponta para `/usr/local/bin/rios-session`, que passa a existir
   na imagem. Validado só pela árvore simulada em `tests/test-build-image.sh`
   (sem root/debootstrap); falta o boot real da imagem.
2. ~~**Tela de espera e atalho Alt+T.**~~ **Resolvido no build.**
   A tela de espera é copiada para `/usr/local/bin/rios-wait-screen/` (onde o
   daemon a procura) e o atalho Alt+T é instalado via xbindkeys
   (`~dex/.xbindkeysrc` + autostart), com `qterminal` garantindo o
   `x-terminal-emulator`. Falta apenas confirmar no netbook que o DeX não
   captura o Alt+T.
3. **Instalação canônica e boot do serviço.**
   Validado na VM Debian 13: `sudo scripts/install-runtime.sh --user rios`
   instalou em `/usr/local`, habilitou a unidade de usuário e o reboot iniciou
   o daemon com a sessão gráfica. Restam apenas a confirmação física no netbook
   Void/runit, caso esse caminho seja retomado.
4. **Presets `PROFILE`.**
   O `PLAN.md` prevê perfis de resolução/FPS; o daemon ainda não os aplica.
5. ~~**Checagem de versão do scrcpy.**~~ **Resolvido no runtime.**
   O `prepare_device` lê `scrcpy --version`: versão anterior a **3.0** (mínimo
   de `--new-display`) gera aviso cedo e o método A é recusado com mensagem
   clara, seguindo para B/C no modo `auto`; com `METHOD=new-display` a tela de
   espera pede a instalação de 3.0+ (ideal **5.0**). Coberto em
   `tests/test-fallback.sh` com `MOCK_SCRCPY_VERSION=2.4`. Falta apenas ver a
   mensagem no netbook real.
6. **Detecção de imagem preta.**
   O watchdog agora exige janela X11 ou textura no log do `scrcpy`, mas ainda
   não vê pixels (limitação L1). Se a bancada mostrar
   travamento com processo de pé, será preciso capturar a janela (`xdotool`).
7. **Testes faltantes.**
   Sem cobertura para preset `PROFILE` e recuperação de log corrompido. A
   checagem de versão do scrcpy já tem caso em `tests/test-fallback.sh`.

---

## 4. Lacuna do artigo

A **Seção 3** (atribuição e descrição da frente P2) ainda não foi escrita. O
repositório não tem `.tex` nem `.bib`; o texto do artigo está fora dele.

---

## 5. Ordem sugerida

1. Bancada T3–T7 com a Larissa (desbloqueia as demais decisões).
2. Corrigir o que a bancada revelar (L1/L2 e versão do scrcpy).
3. Fechar o empacotamento P3: runtime + config já vão para a imagem (§3, item 1);
   falta gerar a imagem e validar o boot com autologin, tela de espera e
   journal + arquivo rotativo (`svlogd` não se aplica ao Debian).
4. Escrever a Seção 3 do artigo com os resultados de T3–T7.
5. Reavaliar presets `PROFILE` e completar os testes faltantes.

> A repetição no Debian 13 (VM) já foi feita. O serviço systemd já está
> implementado e testado, e o runtime já é empacotado na imagem (árvore
> simulada em teste). O que ainda depende da VM/hardware é o build completo, o
> boot com autologin e a tela de espera reais na imagem.
