# Throwaway app: reproduces the Docker socket stream cut on Clever Cloud.
FROM alpine:3.21
RUN apk add --no-cache docker-cli socat busybox-extras
COPY repro.sh entrypoint.sh /
RUN chmod +x /repro.sh /entrypoint.sh
EXPOSE 8080
ENTRYPOINT ["/entrypoint.sh"]
