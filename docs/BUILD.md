# riOS — Manual de Construção da Imagem e Gravação

Este documento detalha o processo de compilação da imagem do **riOS** (`rios.img`), a conferência de integridade com SHA-256 e os procedimentos para criação do **Live USB** e **Instalação no HD** do netbook alvo (**Asus Eee PC 1015BX**).

---

## 1. Visão Geral da Arquitetura de Build

O build da imagem **não deve ser executado no netbook alvo** (o Eee PC 1015BX possui CPU AMD C-60 lenta, 1,5 GiB de RAM e HDD de 5400 rpm). A imagem é construída em um computador de desenvolvimento (host x86_64 rodando Debian, Ubuntu ou Linux Mint).

```
Host de Bancada (x86_64 / Linux Mint, Debian ou Ubuntu)
  │
  ├── 1. build/build-rios.sh (fallocate + losetup + parted GPT)
  ├── 2. debootstrap trixie (main, contrib, non-free-firmware)
  ├── 3. chroot + build/post-install.sh (LXQt, SDDM, adb, scrcpy, zram)
  ├── 4. grub-install UEFI (x86_64-efi, --removable, bootloader-id=rios)
  └── 5. rios.img (~3 GB) + SHA256SUMS
```

A partir do mesmo artefato (`rios.img`), suportam-se duas formas de implantação:
- **Variante A — Live USB**: gravada em pendrive via [`scripts/make-live-usb.sh`](../scripts/make-live-usb.sh), permitindo validação com o HD interno 100% intocado.
- **Variante B — Instalação no HD**: gravada no disco rígido do netbook via [`scripts/install-on-disk.sh`](../scripts/install-on-disk.sh), com backup automático da tabela GPT e ESP anterior.

---

## 2. Pré-requisitos no Host de Build

### 2.1 Hardware e Sistema Operacional
- Arquitetura: `x86_64` (amd64).
- Sistema Operacional: Debian 12/13, Ubuntu 22.04/24.04, Linux Mint 21/22 ou compatível.
- Espaço em disco livre: mínimo de **10 GB** livres na partição de trabalho.
- Conexão com a internet para download dos pacotes Debian via APT e binários oficiais.
- Acesso como `root` (via `sudo`).

### 2.2 Pacotes Necessários no Host
Instale as ferramentas necessárias executando no host:

```bash
sudo apt update
sudo apt install -y \
    debootstrap \
    parted \
    grub-efi-amd64 \
    dosfstools \
    e2fsprogs \
    util-linux \
    wget \
    ca-certificates \
    rsync \
    git
```
### 2.3 Ambiente de Build Validado

O ambiente utilizado para preparar e validar o host de construção foi:

| Componente | Versão / Informação |
|---|---|
| Sistema operacional | Linux Mint 22.3 (Zena) |
| Arquitetura | x86_64 |
| Base da distribuição | Ubuntu 24.04 (Noble) |
| glibc | 2.39 |
| debootstrap | 1.0.134ubuntu2 |
| parted | 3.6-4build1 |
| grub-efi-amd64 | 2.12-1ubuntu7.3 |
| dosfstools | 4.2-1.1build1 |
| e2fsprogs | 1.47.0-2.4~exp1ubuntu4.1 |
| util-linux | 2.39.3-9ubuntu6.6 |
| wget | 1.21.4-1ubuntu4.5 |
| rsync | 3.2.7-1ubuntu1.5 |
| git | 1:2.43.0-1ubuntu7.4 |

**Versão do scrcpy oficial:**

- Versão: `5.0`
- Arquivo: `scrcpy-linux-x86_64-v5.0.tar.gz`
- SHA-256: `f052ad9eb981879e8c5f066c5ef122b39b6c9853b383d6497219030e6549baed`
- Origem: [GitHub – Genymobile/scrcpy](https://github.com/Genymobile/scrcpy/releases/tag/v5.0)

O executável oficial foi baixado, teve sua integridade verificada pelo SHA-256 e retornou corretamente a versão `scrcpy 5.0` no host Linux Mint.

**Fallback:** caso a instalação pelo tarball oficial não seja possível, o script tenta instalar o pacote `scrcpy` pelo repositório Debian Trixie Backports.

### 2.4 Validação do scrcpy no Debian Trixie

Os testes foram realizados em um ambiente Debian Trixie x86_64 criado com `debootstrap`, isolado do sistema hospedeiro Linux Mint.

**1. Teste do tarball oficial**

- Versão testada: `scrcpy 5.0`.
- URL: `https://github.com/Genymobile/scrcpy/releases/download/v5.0/scrcpy-linux-x86_64-v5.0.tar.gz`.
- SHA-256 conferido com sucesso.
- glibc do Debian Trixie: `2.41`.
- Executável iniciado corretamente com `scrcpy --version`.
- Dependências verificadas com `ldd`, sem bibliotecas ausentes (`not found`).

**Resultado:** compatibilidade de inicialização confirmada no Debian Trixie.

**2. Teste do fallback pelo Trixie Backports**

- Repositório: `trixie-backports`.
- Pacote: `scrcpy`.
- Versão disponibilizada: `3.3.4-1~bpo13+1`.
- Arquitetura: `amd64`.
- Instalação realizada com sucesso usando `apt-get install -t trixie-backports scrcpy`.
- Executável iniciado e dependências apresentadas corretamente.

**Resultado:** fallback instalado e testado com sucesso.

**Conclusão:** o tarball oficial do scrcpy 5.0 é compatível com o ambiente Debian Trixie testado. O pacote scrcpy 3.3.4 do Trixie Backports permanece como alternativa caso a instalação pelo tarball oficial não seja possível.

---

## 3. Passo a Passo para Gerar a Imagem (`rios.img`)

### 3.1 Clonar o Repositório e Navegar até a Raiz
Certifique-se de estar na raiz do projeto:

```bash
cd /caminho/para/dex-station
```

### 3.2 Verificar Versões Fixadas
O arquivo [`build/VERSIONS.lock`](../build/VERSIONS.lock) contém as versões de kernel, adb e scrcpy.
O `scrcpy` está fixado em **5.0** (mínimo 3.0, primeira versão com `--new-display`):

```bash
cat build/VERSIONS.lock
```

Se desejar atualizar ou fixar o SHA-256 do scrcpy oficial, edite a variável `SCRCPY_SHA256` no arquivo.

### 3.3 Executar o Script de Build
Execute o script principal com privilégios de superusuário:

```bash
sudo ./build/build-rios.sh
```

#### O que o script realiza automaticamente:
1. **Verificação de ambiente**: valida ferramentas (`debootstrap`, `parted`, `losetup`, `mkfs.fat`, etc.) e arquitetura x86_64.
2. **Criação da imagem esparsa**: aloca `rios.img` com 3072 MiB (~3 GB).
3. **Mapeamento em loop device**: cria `/dev/loopX` com suporte a partições (`-P`).
4. **Particionamento GPT**:
   - Partição 1: `ESP` (512 MiB, FAT32, flags `boot, esp`).
   - Partição 2: `root` (restante do espaço, ext4).
5. **Debootstrap**: baixa e descompacta a base Debian `trixie` (repositórios `main`, `contrib`, `non-free-firmware`).
6. **Configuração via chroot**: executa [`build/post-install.sh`](../build/post-install.sh):
   - Instala kernel `linux-image-amd64`, LXQt, SDDM com autologin para `dex`.
   - Baixa e instala o `scrcpy` **5.0** e o Android Debug Bridge (`adb`).
   - Instala o **runtime riOS** com [`scripts/install-runtime.sh`](../scripts/install-runtime.sh) (`--user dex --no-enable`): `rios-session` e `rios-launch` em `/usr/local/bin`, `wait-display.sh` em `/usr/local/lib/rios`, a tela de espera em `/usr/local/bin/rios-wait-screen/` e a configuração em `/etc/rios/config`.
   - Cria o autostart do kiosk (`Exec=rios-session`), o atalho global **Alt+T** (xbindkeys a partir de `~dex/.xbindkeysrc`) e o `lxqt.conf` sem compositor, via [`build/install-kiosk.sh`](../build/install-kiosk.sh).
   - Habilita `systemd-zram-generator` (1 GB de swap comprimido em RAM).
   - Desativa serviços dispensáveis (`cups`, `avahi-daemon`, `modemmanager`, etc.).
   - Aplica os arquivos do diretório [`build/overlay/`](../build/overlay/).

   A unidade de usuário é instalada mas **não habilitada** (`--no-enable`): quem inicia o `rios-session` na imagem é o autostart do LXQt. A unidade fica disponível para `systemctl --user`/`rios-launch`.
7. **Bootloader GRUB UEFI**:
   - Instalação via `grub-install --target=x86_64-efi --removable --no-nvram --bootloader-id=rios`.
   - Gera `grub.cfg` com detecção do kernel instalado.
8. **Finalização**: desmonta todos os sistemas de arquivos, fecha o dispositivo loop e gera o hash no arquivo `SHA256SUMS`.

### 3.4 Conferir o empacotamento do runtime sem gerar a imagem

O build tem um modo seguro (sem root, sem debootstrap) que monta apenas a árvore de runtime da imagem em um diretório e falha se o `Exec=rios-session` do autostart não resolver:

```bash
./build/build-rios.sh --stage-image /tmp/rios-imagem --stage-user "$(id -un)"
```

A suíte automatizada cobre esse caminho em [`tests/test-build-image.sh`](../tests/test-build-image.sh):

```bash
bash tests/run-tests.sh build-image
```

---

## 4. Como Verificar o SHA-256

Após o término do build, o checksum SHA-256 é registrado em `SHA256SUMS`. Para validar a integridade da imagem:

```bash
sha256sum -c SHA256SUMS
```

Saída esperada:
```text
rios.img: SUCESSO
```

Caso queira calcular manualmente:
```bash
sha256sum rios.img
cat SHA256SUMS
```

---

## 5. Como Gravar o Live USB

O Live USB permite inicializar o netbook pelo pendrive mantendo o disco rígido interno totalmente intocado (critério de aceite T8).

### 5.1 Identificar o Pendrive
Conecte um pendrive de no mínimo 4 GB (recomendado 8 GB+) e identifique o dispositivo:

```bash
lsblk -o NAME,SIZE,TYPE,MODEL,TRAN
```
*Exemplo: `/dev/sdb`*. **Certifique-se de selecionar o pendrive e não seu disco de trabalho!**

### 5.2 Gravar com `make-live-usb.sh`
Execute:

```bash
sudo ./scripts/make-live-usb.sh /dev/sdX rios.img
```
*(Substitua `/dev/sdX` pelo dispositivo correto, por exemplo `/dev/sdb`)*.

O script:
- Recusa se houver partições montadas no dispositivo;
- Exibe o resumo do alvo e exige confirmação digitando `SIM`;
- Grava via `dd bs=4M conv=fsync status=progress`;
- Executa `sync` e lê os dados gravados para comparar o SHA-256 com a imagem original.

---

## 6. Como Instalar no HD Interno do Netbook

Para transformar o Eee PC 1015BX em uma estação riOS dedicada e permanente:

```bash
sudo ./scripts/install-on-disk.sh /dev/sda rios.img
```

### Mecanismos de Proteção e Etapas:
1. **Verificação de disco inteiro**: rejeita se for passada uma partição (ex: `/dev/sda1`).
2. **Confirmação dupla**: exige digitação de `APAGAR` em duas etapas consecutivas.
3. **Backup preventivo**:
   - Salva a tabela GPT atual com `sgdisk` e `sfdisk`;
   - Salva os primeiros 2 MiB do disco físico (`dd`);
   - Compacta o conteúdo da partição ESP atual (`/boot/efi`);
   - Compacta `/etc` e `/home` atuais para salvaguarda em `backups/backup-pre-install-<timestamp>/`.
4. **Particionamento e Cópia**:
   - Recria tabela GPT com ESP de 512 MiB e root ext4;
   - Transfere o rootfs da imagem via `rsync -aHAX`;
   - Atualiza `/etc/fstab` com os novos UUIDs do disco;
   - Instala o GRUB UEFI com `bootloader-id=rios` e `--removable`.

---

## 7. Como Reproduzir o Build em Outro Host

Para compilar a imagem em qualquer outra máquina Linux x86_64:

1. Instale o Git e clone este repositório:
   ```bash
   git clone <URL_DO_REPOSITORIO> rios
   cd rios
   ```
2. Instale as dependências:
   ```bash
   sudo apt update && sudo apt install -y debootstrap parted grub-efi-amd64 dosfstools e2fsprogs util-linux wget ca-certificates rsync
   ```
3. Inicie o processo:
   ```bash
   sudo ./build/build-rios.sh
   ```

O processo é automatizado e gera exatamente a mesma estrutura de particionamento e configuração da estação riOS.
