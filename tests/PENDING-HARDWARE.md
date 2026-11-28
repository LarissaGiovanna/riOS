# riOS — testes pendentes de hardware

Tabela de acompanhamento da matriz de testes do [`PLAN.md`](../PLAN.md) §11.
A coluna **Testável em VM?** indica se o teste pode ser executado na máquina
virtual (VirtualBox — ver [`docs/virtualbox-simulacao.md`](../docs/virtualbox-simulacao.md))
sem o Samsung e sem o Eee PC 1015BX. Os demais exigem a bancada real.

| ID | Descrição | Testável em VM? | Status (bancada 1015BX) | Pré-validação (Mint + Galaxy S24, Android 17 / One UI 9) |
|---|---|---|---|---|
| T0 | Build repetível: `sha256sum` registrado; dois builds seguidos sem erro | PODE RODAR EM VM | ⬜ Pendente (depende de `build/`) | — |
| T1 | Chroot coerente: nenhum serviço falhando; `systemd-analyze` sem caminho crítico | PODE RODAR EM VM | ⬜ Pendente (depende de `build/`) | — |
| T2 | Boot completo: autologin → LXQt → tela de espera em < 90 s | PODE RODAR EM VM | ⬜ Pendente | — |
| T3 | Detecção: celular plugado é detectado; mensagem de autorização aparece | SÓ HARDWARE | 🟡 Mock cobre os estados; falta o Galaxy | ✅ Aprovado no S24. Detecção/autorização/keyguard e 6/6 itens do checklist; ressalvas: sem unplug físico e sem keyguard com PIN forte. [`T3.md`](../docs/medicoes/pre-validacao-galaxy/T3.md) |
| T4 | DeX virtual: barra de tarefas + janela redimensionável no display virtual | SÓ HARDWARE | ⬜ Pendente | ✅ Núcleo aprovado. DeX em display `VIRTUAL` 1024×600 em ~2 s, com taskbar e app aberto; janela do host redimensionável. Não exercitado: arrastar/redimensionar a janela do app. [`T4.md`](../docs/medicoes/pre-validacao-galaxy/T4.md) |
| T5 | Entrada: clique, arrasto, rolagem e digitação ABNT2 (acentos, ç) | SÓ HARDWARE | ⬜ Pendente | — |
| T6 | Hotplug: unplug → limpeza sem display órfão; replug → sessão nova | SÓ HARDWARE | 🟡 Mock cobre o ciclo; falta o Galaxy | 🟡 Aprovado no substituto lógico (`kill-server`): 10/10 ciclos, queda detectada em 1,7–4,6 s e sessão nova em 0–3,5 s. **Faltam** o unplug físico e o item “desligar o netbook”. [`T6.md`](../docs/medicoes/pre-validacao-galaxy/T6.md) |
| T7 | Fallback: método A forçado a falhar → B → C, cada um exibindo imagem | PODE RODAR EM VM | 🟡 Automatizado em `tests/test-fallback.sh`; executado no Debian 13 (VM); falta a imagem no Galaxy | ✅ Aprovado. B e C exibem imagem; A→B < 1 s e A→B→C ~1–2 s. Achado: watchdog aceita “processo vivo” como imagem (falso positivo de 30 s). [`T7.md`](../docs/medicoes/pre-validacao-galaxy/T7.md) |
| T8 | Live USB: boot pelo pendrive; **HD intocado** (tabela e checksums inalterados) | PODE RODAR EM VM | ⬜ Pendente | — |
| T9 | Rede: dados trafegam pelo USB; internet via tethering opcional | SÓ HARDWARE | ⬜ Pendente | ✅ Dados pelo canal adb (`ping` 3/3 com DNS, `adb reverse` e `adb forward`). **Tethering USB não exercitado** (gadget em `mtp`). [`T9.md`](../docs/medicoes/pre-validacao-galaxy/T9.md) |
| T10 | Instalação HD: backup gerado; imagem gravada; GRUB instalado; boot pelo HD | PODE RODAR EM VM | ⬜ Pendente (depende de `build/` e `scripts/`) | — |
| T11 | Performance: CPU < 60% e RAM < 450 MB em repouso por 30 min; sem travamento | SÓ HARDWARE | ⬜ Pendente | — |
| T12 | Energia: celular carregando via hub alimentado; temperatura estável | SÓ HARDWARE | ⬜ Pendente | — |
| T13 | Recuperação: `Ctrl+Alt+F2` → TTY; `rios-launch restart`; saída de emergência | PODE RODAR EM VM | 🟡 `test-cli.sh` cobre restart/stop; falta o TTY | — |
| T14 | Autonomia: sem celular, não trava, não reinicia; tela de espera persistente | SÓ HARDWARE | ⬜ Pendente | — |

> **Legenda da coluna de pré-validação:** resultados obtidos fora da bancada
> oficial, em host Linux Mint 22.3 (1360×768) + Galaxy S24 `SM-S921B`
> (Android 17 / One UI 9), em 25–27/11/2026. Não substituem a validação no
> Eee PC 1015BX; os relatórios completos estão em
> [`docs/medicoes/pre-validacao-galaxy/`](../docs/medicoes/pre-validacao-galaxy/).
> A coluna **Status (bancada 1015BX)** permanece a referência para o fechamento
> do M2.

## Testes automatizados disponíveis hoje

Os testes abaixo rodam sem celular, sem root e sem o netbook (usam os mocks em
`tests/mock/`):

```sh
tests/run-tests.sh          # roda a suíte inteira e resume os resultados
tests/test-config.sh        # parsing, defaults, zeros à esquerda e --max-cycles
tests/test-state-machine.sh # IDLE → PREPARING → RUNNING → cleanup → IDLE
tests/test-fallback.sh      # A→B→C com falha total; B e C assumindo a sessão
tests/test-device-states.sh # sem aparelho, não autorizado, offline, bloqueado, sem adb
tests/test-cli.sh           # start/status/logs/restart/stop/shell, resolução e ruído do adb
tests/test-coleta-desempenho.sh # contrato do coletor (CSV, .meta.md e índice)
```

A suíte completa tem **307 casos em 8 arquivos** e foi projetada para rodar sem
root, celular ou rede. Ela foi executada no host original (Mint) e repetida na
**VM Debian 13**; o detalhe da revisão e o roteiro de bancada estão em
[`docs/revisao-p2.md`](../docs/revisao-p2.md). A falha apontada em 27/11/2026 em
`tests/test-coleta-desempenho.sh` (campo `cel_pct` do CSV recebendo vírgulas do
histórico do `dumpsys battery` do Galaxy conectado) foi corrigida: o parser agora
ancora em `level:`/`temperature:` no início da linha e o teste traz uma regressão
com `adb` falso no formato do Android 17. A suíte passa inteira.

Os testes que dependem do celular real (T3–T6, T9, T11, T12, T14) devem ser
executados na bancada, com o aparelho desbloqueado e a depuração USB autorizada.
