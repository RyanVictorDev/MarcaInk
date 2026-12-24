# A versão precisa ser igual ou mais nova que a do banco na Railway (18).
FROM postgres:18-bookworm

RUN apt-get update -qq && \
    apt-get install --no-install-recommends -y ca-certificates gnupg rclone

COPY backup.sh restaurar.sh /usr/local/bin/
RUN chmod +x /usr/local/bin/backup.sh /usr/local/bin/restaurar.sh

USER postgres
WORKDIR /tmp
ENTRYPOINT []
CMD ["backup.sh"]
