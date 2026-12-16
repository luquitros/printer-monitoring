# Impressora de rede simulada, usada pelo modo demo e pelo teste ponta a ponta.
# Responde SNMP (snmpsim) em 161/udp e serve uma "interface web" em 80/tcp.
# Os dados SNMP vêm de um diretório montado em /data (arquivos .snmprec).
FROM python:3.13-slim

RUN pip install --no-cache-dir snmpsim==1.3.0 \
    && useradd --uid 10001 --no-create-home --shell /usr/sbin/nologin simulator

COPY www/ /srv/www/
COPY --chmod=0755 entrypoint.sh /usr/local/bin/entrypoint.sh

USER simulator
ENTRYPOINT ["/usr/local/bin/entrypoint.sh"]
