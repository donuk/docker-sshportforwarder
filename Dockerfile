FROM alpine:3.24.4

RUN apk add --no-cache openssh-client

COPY entrypoint.sh /entrypoint.sh
COPY test.sh /test.sh
RUN chmod +x /entrypoint.sh /test.sh

HEALTHCHECK --interval=30s --timeout=3s --start-period=10s --retries=3 \
    CMD nc -z -w 2 127.0.0.1 "${HEALTHCHECK_LOCAL_PORT:-1080}" || exit 1

ENTRYPOINT ["/entrypoint.sh"]
