#!/bin/sh
# Sobe a "interface web" em segundo plano e o agente SNMP em primeiro plano.
# As portas 80 e 161 exigem net.ipv4.ip_unprivileged_port_start=0 (definido no
# docker-compose.demo.yml), pois o container não roda como root.
set -eu

python -m http.server 80 --directory /srv/www >/dev/null 2>&1 &

# A demo usa só SNMP v1/v2c. Declarar um usuário SNMPv3 sem chaves desliga a
# criptografia do usuário padrão do snmpsim (que exigiria o pacote "cryptography").
exec snmpsim-command-responder \
    --data-dir=/data \
    --cache-dir=/tmp/snmpsim \
    --agent-udpv4-endpoint=0.0.0.0:161 \
    --v3-user=simulator \
    --log-level=error
