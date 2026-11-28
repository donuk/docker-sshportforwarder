FROM alpine:3.24.4

RUN apk add --no-cache openssh-client

COPY entrypoint.sh /entrypoint.sh
COPY test.sh /test.sh
RUN chmod +x /entrypoint.sh /test.sh

ENTRYPOINT ["/entrypoint.sh"]
