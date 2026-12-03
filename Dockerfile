FROM docker.io/louislam/uptime-kuma:2.5.9

ARG UPTIME_KUMA_PORT=3001
WORKDIR /app
RUN mkdir -p /app/data && apt-get update && apt-get install -y --no-install-recommends sqlite3 curl ca-certificates && rm -rf /var/lib/apt/lists/*
COPY --from=docker.io/rclone/rclone:1.72.1 /usr/local/bin/rclone /usr/local/bin/rclone

ENV TZ=Asia/Jakarta
RUN ln -snf /usr/share/zoneinfo/$TZ /etc/localtime && echo $TZ > /etc/timezone

COPY run.sh /usr/local/bin/run.sh
RUN chmod +x /usr/local/bin/run.sh

EXPOSE ${UPTIME_KUMA_PORT}
CMD ["/usr/local/bin/run.sh"]
