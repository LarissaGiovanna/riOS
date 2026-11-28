# Insumo para o ART-05 — pré-validação no Galaxy S24

Dados prontos para o artigo, extraídos dos relatórios
[`T3.md`](T3.md), [`T4.md`](T4.md), [`T6.md`](T6.md), [`T7.md`](T7.md) e
[`T9.md`](T9.md). Ambiente: host Linux Mint 22.3 (X11, **1360×768**) +
Samsung Galaxy S24 `SM-S921B` (`e1s`), **Android 17 / One UI 9**
(`oneui=90000`), build `CP2A.260605.016.S921BXXSIEZJ1`, `adb` 34.0.4-debian,
`scrcpy` 5.0. Coleta em 25–27/11/2026.

## Tabela de resultados

| Teste | O que foi medido | Resultado observado | Evidência |
|---|---|---|---|
| **T3** — detecção e keyguard | Detecção do aparelho, autorização, tela bloqueada, mensagens de espera | Aprovado. `PREPARING` → `RUNNING` (método A) com 3 settings aplicados; bloqueado mostra “Desbloqueie o celular” em < 1 s (`--once`) e ~2 s (`--max-cycles 2`); bloqueio durante a sessão mantém o loop vivo; `unauthorized`, sem aparelho e sem `adb` exibem a mensagem certa | [`T3.md`](T3.md) §3–§5 |
| **T4** — DeX virtual (método A) | `scrcpy --new-display=1024x600/160` no Galaxy real | Aprovado no núcleo. Janela do host em **1 s**, display `VIRTUAL` 1024×600 @160 dpi em **~2 s**, desktop DeX com taskbar e app aberto; sessão estável por 82 s; cleanup sem display órfão | [`T4.md`](T4.md) §4–§5 |
| **T6** — hotplug e limpeza | Queda da visão do adb durante `RUNNING` e `PREPARING`; overlay órfão | Aprovado no substituto lógico (`kill-server`): **10/10** ciclos com queda detectada, scrcpy encerrado e `overlay_display_devices=null`; queda em `PREPARING` não travou; overlay órfão removido no `prepare_device` | [`T6.md`](T6.md) §4–§6 |
| **T7** — fallbacks A→B→C | B e C forçados; falha de A; tempo de troca | Aprovado. B e C exibem imagem; A→B e A→B→C assumem em **< 2 s**; `status` publica `RUNNING` só após os 15 s do watchdog; cleanup sem overlay | [`T7.md`](T7.md) §3–§5 |
| **T9** — rede pelo USB | `ping`/DNS no aparelho; `adb reverse` e `adb forward` | Aprovado no que não exige ação física. `ping 1.1.1.1` 3/3 (0% perda, ~73 ms de média), DNS OK; `reverse` entregou requisição do aparelho ao host (HTTP 200) e `forward` entregou `T9-forward-ok` ao host | [`T9.md`](T9.md) §3–§5 |

## Tempos de fallback e de recuperação

| Evento | Tempo observado |
|---|---|
| T4 — janela do scrcpy no host | 1 s |
| T4 — display virtual DeX criado | ~2 s |
| T7 — A falho → B iniciado | < 1 s |
| T7 — A falho → B falho → C iniciado | ~1–2 s |
| T7 — `status` declara `RUNNING` após a troca | ~15 s (espera do `BLACKOUT_TIMEOUT`) |
| T6 — queda detectada (`RUNNING` → `IDLE`) | 1,7–4,6 s (10 ciclos) |
| T6 — nova sessão método A após o retorno | 0–3,5 s |
| T9 — `ping` médio a `1.1.1.1` | ~73 ms |

> Leitura: a troca efetiva de método é quase imediata (< 2 s); o atraso de ~15 s
> é só a **publicação** de `RUNNING` pelo watchdog. A janela já está na tela
> antes disso.

## Achados que entram no texto

- **Watchdog aceita processo vivo como imagem (T7).** Um `scrcpy` que dormiu
  30 s sem abrir janela permaneceu em `RUNNING/METHOD=A`; só caiu quando o
  processo morreu. Um scrcpy travado/pintando preto pode passar por saudável.
- **Heurística de keyguard frágil (T3/F1).** No One UI 9 a regex só casa por
  `mDreamingLockscreen=true`; `isKeyguardShowing` não é coberto.
- **`--once` não encerra com aparelho desbloqueado (T3/F4).** O limite cobre
  apenas a espera; a sessão aberta segue até receber sinal.
- **Fallback B espelha o display 0 (T7).** O overlay é criado, mas a janela
  mostra o espelho da tela, não um DeX no display extra.

## Frase de limitação pronta para o ART-05

> Os resultados de T3, T4, T6, T7 e T9 foram obtidos em **pré-validação** com um
> Galaxy S24 (`SM-S921B`) em **Android 17 / One UI 9**, hospedado em um Linux
> Mint com tela de 1360×768 — portanto **fora da bancada oficial** (Eee PC
> 1015BX, painel 1024×600 e One UI 8 / Android 16). Eles comprovam a reação do
> daemon e a presença de imagem, mas não medem desempenho, consumo de energia
> nem a digitação no teclado ABNT2 do netbook; o hotplug foi exercitado por
> queda lógica do adb (`kill-server`), não por unplug físico.

## Ressalvas por teste

| Teste | O que **não** foi coberto |
|---|---|
| T3 | Unplug físico do cabo; keyguard com PIN/padrão forte; AOD/doze |
| T4 | Arrastar/redimensionar a janela do app no DeX; CPU/RAM/fps no alvo |
| T6 | Unplug/replug físico; desligar o netbook com a sessão ativa |
| T7 | Falha nativa do scrcpy/One UI (falha simulada por shim); vídeo/fps |
| T9 | Tethering USB (`rndis`); throughput sobre interface USB; dados móveis |
