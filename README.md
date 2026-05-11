# macswap — plug-and-play

Troca o **MAC da Wi-Fi** com um único arquivo por sistema operacional.
Sem build, sem Python, sem PyInstaller — usa só ferramentas que cada SO
já traz de fábrica. Útil para reiniciar o temporizador de portais
cativos (hotéis, aeroportos, cafés).

> Uso consciente: pode violar os Termos de Uso da rede. Use no seu
> próprio dispositivo, em situações em que isso seja legal e aceitável.
> Nunca preencha dados reais (e-mail/telefone) no portal — são coletados
> para marketing.

## Como usar

Baixe **só o arquivo do seu SO** e execute. Cada script pede privilégio
sozinho (sudo no Unix, UAC no Windows).

### Linux — `macswap-linux.sh`

```bash
chmod +x macswap-linux.sh
./macswap-linux.sh
```

- Self-elevate via `sudo` (pede senha se precisar).
- Usa `ip` (sempre presente). Se faltar, instala `iproute2`
  automaticamente via `apt`/`dnf`/`pacman`/`zypper`/`apk`.
- Se houver `nmcli`, reconecta no NetworkManager sozinho.

### macOS — `macswap-macos.sh`

```bash
chmod +x macswap-macos.sh
./macswap-macos.sh
```

- Usa `ifconfig` + `networksetup` + `airport` (tudo nativo, zero deps).
- Re-associa ao SSID atual automaticamente após a troca.

### Windows — `macswap-windows.cmd`

**Duplo clique no arquivo.** Só isso.

- Pede UAC sozinho.
- Embute o PowerShell internamente e o executa com `-ExecutionPolicy Bypass`.
- Edita `NetworkAddress` no registro do driver e reinicia o adaptador.

## Opções (todos os SOs)

```text
(sem args)                  detecta a Wi-Fi e troca por MAC aleatório
--show                      só mostra o MAC atual
--restore                   restaura o MAC original salvo
-i <iface>                  interface explícita (ex.: wlan0, en0, "Wi-Fi")
-m <AA:BB:CC:DD:EE:FF>      MAC específico (ex.: clonar dispositivo já liberado)
```

> No Windows o `.cmd` plug-and-play roda sem flags. Para flags, abra um
> CMD/PowerShell como Administrador e chame: `macswap-windows.cmd -m AABBCCDDEEFF`.

## Fluxo no hotel/aeroporto

1. Conecte no Wi-Fi e use os 90 min normalmente.
2. Quando o tempo acabar, rode o script do seu SO.
3. Reconecte ao Wi-Fi — o portal trata você como cliente novo. Refaça
   o "aceite" (com dados fictícios) e ganhe outros 90 min.

## Detalhes técnicos

- O MAC gerado tem o bit **locally-administered** setado (1º octeto
  termina em `2`, `6`, `A` ou `E`) — drivers Windows costumam exigir.
- O MAC original é salvo em:
  - Linux/macOS: `~/.macswap_original`
  - Windows: `%USERPROFILE%\.macswap\original_macs.json`
- Use `--restore` para voltar ao MAC de fábrica.

## Quando NÃO vai funcionar

- Rede que filtra por **DHCP Client-ID** ou **fingerprint TLS** além
  do MAC → MAC sozinho não basta.
- Driver Wi-Fi que **rejeita o MAC** silenciosamente → o script detecta
  e avisa; rode de novo (cada execução gera um valor diferente).
- Portal que vincula sessão por **cookie + MAC** → limpe cookies do
  navegador antes do próximo aceite.

Nesses casos, a saída clássica é VPN, túnel DNS (iodine) ou IPv6 (se o
roteador deixar passar).
