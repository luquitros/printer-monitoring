# Printer Monitoring

Monitoramento de impressoras de rede com **Prometheus**, **Grafana** e
**Alertmanager**: status online/offline, interface web, níveis de toner,
cilindro e papel, atolamentos, contadores de páginas e alertas por e-mail,
Microsoft Teams ou Telegram. Funciona com qualquer impressora que fale SNMP e
siga o Printer-MIB (RFC 3805): Brother, HP, Epson, Kyocera, Ricoh, Lexmark,
Samsung, Xerox e outras.

![Dashboard "Impressoras — Visão geral"](docs/dashboard.png)

## O que vem pronto

- **Dashboard** em português: status de cada impressora, menor suprimento,
  disponibilidade, nível de cada toner/cilindro/caixa de resíduo, **previsão de
  troca** (dias até acabar, pelo consumo médio), papel nas bandejas, condições
  informadas pela impressora, alertas ativos e páginas impressas.
- **16 alertas de impressora**, com testes unitários: impressora fora do ar, rede instável, SNMP ou
  interface web sem resposta, suprimento baixo/acabando, caixa de resíduo
  cheia, papel atolado, sem papel, tampa aberta, bandeja de saída cheia,
  manutenção solicitada e impressora em erro, além de 6 alertas da própria stack.
- **Notificações** agrupadas, em português e no horário de Brasília, só em
  horário comercial para problemas de impressora (configurável).
- **Inventário em um arquivo YAML**: cadastrar uma impressora não exige
  reiniciar nada.
- **Modo demonstração** com impressoras simuladas, para conhecer tudo sem
  tocar na rede.
- Containers com versões fixas, sem root, somente leitura, sem capabilities e
  com healthcheck; CI que valida as configurações e sobe a demo a cada mudança.

## Como funciona

```mermaid
flowchart LR
  inv[/"prometheus/targets/*.yml<br>(inventário)"/] --> prom
  prom[Prometheus] -- ping / web --> bb[blackbox-exporter] --> imp[(Impressoras)]
  prom -- SNMP --> snmp[snmp-exporter] --> imp
  prom -- alertas --> am[Alertmanager] --> notif["E-mail · Teams · Telegram"]
  graf[Grafana] -- consultas --> prom
```

| Componente        | Função                                                | Acesso                          |
| ----------------- | ----------------------------------------------------- | ------------------------------- |
| Grafana           | Dashboards                                            | `http://<servidor>:3000`        |
| Prometheus        | Coleta, histórico (365 dias) e regras de alerta       | `http://127.0.0.1:9090`         |
| Alertmanager      | Agrupa, silencia e envia as notificações              | `http://127.0.0.1:9093`         |
| blackbox-exporter | Ping e teste da interface web das impressoras         | interno                         |
| snmp-exporter     | Lê suprimentos, bandejas, contadores e erros via SNMP | interno                         |

## Requisitos

- Docker com Docker Compose v2 (Linux, ou Docker Desktop no Windows/macOS)
- `make` (no Windows, use o WSL ou rode os comandos `docker compose` do Makefile)
- Servidor com acesso às impressoras: ICMP (ping), TCP 80/443 e **UDP 161 (SNMP)**

## Começando

```bash
git clone https://github.com/luquitros/printer-monitoring.git
```

```bash
cd printer-monitoring
```

```bash
make init
```

O `make init` cria o `.env` (com uma senha aleatória para o Grafana) e o
inventário `prometheus/targets/printers.yml`. Cadastre suas impressoras nele e
suba a stack:

```bash
make up
```

Abra `http://<servidor>:3000`, entre com o usuário `admin` e a senha que está
em `GRAFANA_ADMIN_PASSWORD` no `.env`. O dashboard **Impressoras — Visão
geral** abre direto.

### Quer só ver funcionando?

```bash
make demo
```

Sobe tudo com duas impressoras simuladas (uma Brother com toner baixo e uma HP
colorida com papel atolado) e uma terceira que não existe, fora do ar. Os
alertas começam a disparar em ~5 minutos. Para remover a demo e seus dados:

```bash
make demo-down
```

## Cadastrando impressoras

Edite `prometheus/targets/printers.yml` (o modelo comentado está em
[`prometheus/printers.example.yml`](prometheus/printers.example.yml)):

```yaml
- targets: ["192.168.0.50"]
  labels:
    printer: "Brother HL-L5102DW - Financeiro"
    location: "Matriz - 2º andar"

- targets: ["192.168.0.51"]
  labels:
    printer: "HP Color LaserJet M479 - Marketing"
    location: "Matriz - 3º andar"
    http_url: "https://192.168.0.51/"   # interface web só em HTTPS

- targets: ["192.168.0.60"]
  labels:
    printer: "Epson L3250 - Recepção"
    location: "Filial Centro"
    snmp_auth: "public_v1"              # impressora antiga, só SNMP v1
```

| Campo        | Para que serve                                                         |
| ------------ | ---------------------------------------------------------------------- |
| `targets`    | IP ou hostname (sem `http://` e sem porta)                             |
| `printer`    | Nome amigável exibido nos painéis e alertas (padrão: o endereço)       |
| `location`   | Local (filial, andar, setor); vira filtro no dashboard                 |
| `snmp_auth`  | Credencial SNMP: `public_v2` (padrão), `public_v1` ou uma sua          |
| `http_url`   | URL da interface web, se não for `http://<endereço>/`                  |
| `probe_http` | `"false"` para não testar a interface web                              |
| `probe_snmp` | `"false"` para monitorar só por ping                                   |

O Prometheus relê o inventário sozinho em até 1 minuto. Rode `make validate`
para conferir a sintaxe. Para diagnosticar uma impressora:

```bash
make probe IP=192.168.0.50
```

```bash
make snmp-test IP=192.168.0.50
```

### Habilitando o SNMP na impressora

Na interface web da impressora, procure **Rede › Protocolos › SNMP** (o nome
varia por fabricante) e habilite **SNMP v1/v2c** com acesso de leitura. Em
muitas Brother e HP ele já vem ligado com a comunidade `public`.

### Comunidade própria ou SNMPv3

Recomendado em produção. Copie o modelo, ajuste e recarregue:

```bash
cp snmp-exporter/auths.example.yml snmp-exporter/auths.yml
```

```bash
make reload
```

Depois indique a credencial em cada impressora com `snmp_auth`. O
`auths.yml` fica fora do git.

## Alertas

| Alerta                             | Quando dispara                                              | Severidade |
| ---------------------------------- | ----------------------------------------------------------- | ---------- |
| PrinterDown                        | Sem resposta ao ping por 5 min                              | crítica    |
| PrinterNetworkUnstable             | Caiu e voltou 6 vezes ou mais em 30 min                     | aviso      |
| PrinterSnmpUnreachable             | Responde ao ping, mas não ao SNMP, por 10 min               | aviso      |
| PrinterWebInterfaceDown            | Interface web fora do ar por 15 min                         | aviso      |
| PrinterSupplyLow                   | Toner, cilindro etc. abaixo de 15%                          | aviso      |
| PrinterSupplyCritical              | Suprimento abaixo de 5%                                     | crítica    |
| PrinterWasteContainerAlmostFull    | Caixa de resíduo com menos de 10% livre                     | aviso      |
| PrinterTonerLow / PrinterTonerEmpty| Toner baixo/acabou (impressoras que não informam o %)       | aviso / crítica |
| PrinterPaperJam                    | Papel atolado                                               | crítica    |
| PrinterOutOfPaper                  | Sem papel                                                   | aviso      |
| PrinterDoorOpen                    | Tampa aberta por 10 min                                     | aviso      |
| PrinterOutputTrayFull              | Bandeja de saída cheia                                      | aviso      |
| PrinterReportsOffline              | A impressora se declara offline                             | aviso      |
| PrinterServiceRequested            | Pede manutenção ou a preventiva está atrasada               | aviso      |
| PrinterErrorState                  | Em erro por outro motivo                                    | crítica    |

Há também alertas da própria stack: componente parado, inventário inválido ou
vazio, falha ao recarregar configuração e falha ao enviar notificações. As
regras estão em [`prometheus/rules/`](prometheus/rules/) e são cobertas por
testes unitários (`make test`).

Para evitar ruído: impressora fora do ar suprime os demais alertas dela;
"suprimento acabando" suprime "suprimento baixo"; e os alertas de impressora só
notificam de **segunda a sexta, das 7h às 19h** (horário de Brasília). Alertas
fora do horário esperam o próximo expediente. Ajuste em
`alertmanager/alertmanager.yml` (`time_intervals`).

## Notificações

Por padrão os alertas aparecem no Grafana e no Alertmanager, sem enviar nada.
Em `alertmanager/alertmanager.yml`, no receptor `equipe-ti`, descomente o canal
desejado:

- **E-mail**: preencha o bloco `smtp_*` em `global` (há um exemplo para
  Microsoft 365) e o destinatário.
- **Microsoft Teams**: crie um workflow "Post to a channel when a webhook
  request is received" e salve a URL em `alertmanager/secrets/teams_webhook_url`.
- **Telegram**: salve o token do bot em `alertmanager/secrets/telegram_bot_token`
  e informe o `chat_id`.

Os arquivos de `alertmanager/secrets/` ficam fora do git. Valide e aplique:

```bash
make validate
```

```bash
make reload
```

## Operação

| Comando                         | O que faz                                              |
| ------------------------------- | ------------------------------------------------------ |
| `make up` / `make down`         | Sobe / para a stack (os dados ficam nos volumes)       |
| `make ps` / `make logs S=...`   | Estado e logs dos serviços                             |
| `make reload`                   | Recarrega as configurações sem reiniciar               |
| `make check`                    | Valida as configurações e roda os testes dos alertas   |
| `make probe` / `make snmp-test` | Diagnóstico de uma impressora (`IP=...`)               |

Configurações gerais (portas, URL do Grafana, retenção do histórico) ficam no
`.env`; veja [`.env.example`](.env.example). Para atualizar as versões, altere
as tags em `docker-compose.yml` (o Dependabot abre PRs mensalmente) e rode
`make check && make up`.

**Backup**: os dados ficam nos volumes `printer-monitoring_prometheus-data`,
`printer-monitoring_grafana-data` e `printer-monitoring_alertmanager-data`.
Toda a configuração está neste repositório, exceto `.env`, o inventário,
`snmp-exporter/auths.yml` e `alertmanager/secrets/`: guarde esses arquivos.

## Segurança

- Só o Grafana é publicado na rede. Prometheus e Alertmanager escutam apenas em
  `127.0.0.1` (`ADMIN_BIND_ADDRESS`) e os exporters não são publicados.
- A senha do Grafana não tem valor padrão: o `make init` gera uma aleatória.
- Todos os containers rodam com sistema de arquivos somente leitura, sem
  capabilities Linux e com `no-new-privileges`; os exporters, sem root.
- Prefira uma comunidade SNMP diferente de `public`, ou SNMPv3, e restrinja na
  impressora quem pode consultá-la.

## Problemas comuns

| Sintoma                                    | O que verificar                                                                 |
| ------------------------------------------ | ------------------------------------------------------------------------------- |
| Impressora aparece "Fora do ar"            | `make probe IP=...`; firewall entre o servidor e a impressora liberando ICMP    |
| SNMP com "Falha" e ping OK                 | SNMP habilitado na impressora? Comunidade certa? UDP 161 liberado? `make snmp-test IP=...` |
| Sem dados de suprimento                    | Alguns modelos só informam o estado (toner baixo/acabou), sem percentual         |
| Mudei o inventário e nada aconteceu        | Aguarde 1 min; rode `make validate` (no Docker Desktop, `make reload` ajuda)    |
| Grafana não sobe: "defina GRAFANA_ADMIN_PASSWORD" | Rode `make init` para criar o `.env`                                     |

## Estrutura

```text
├── docker-compose.yml          # stack principal
├── Makefile                    # atalhos (make help)
├── .env.example                # configurações gerais
├── prometheus/
│   ├── prometheus.yml          # jobs de coleta
│   ├── printers.example.yml    # modelo do inventário
│   ├── targets/                # seu inventário (fora do git)
│   ├── rules/                  # regras de alerta e de gravação
│   └── tests/                  # testes unitários dos alertas
├── alertmanager/               # roteamento, modelos de mensagem e segredos
├── blackbox/blackbox.yml       # ping e teste web
├── snmp-exporter/              # módulo SNMP "printer" (Printer-MIB) e credenciais
├── grafana/                    # datasources e dashboard provisionados
└── demo/                       # impressoras simuladas e inventário da demo
```

## Migrando da versão anterior

A versão anterior usava um `prometheus/prometheus.yml` local com o job
`brother-online`. Agora o `prometheus.yml` é versionado e as impressoras ficam
em `prometheus/targets/printers.yml`: rode `make init`, copie para lá os
endereços que você monitorava e rode `make up`. O histórico antigo não é
reaproveitado, pois a stack anterior não usava volume para os dados.
