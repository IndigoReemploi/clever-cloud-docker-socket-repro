#!/bin/sh
# Each test pipes a small shell script into `docker run -i ... sh`, the way a CI runner does:
# attach, send the script, close stdin, read the output until the container exits.
# Every script ends with `exit`, so the container stops by itself whatever happens to stdin.
DIRECT=unix:///var/run/docker.sock
RELAY_SOCK=/run/docker-relay.sock
RELAY=unix://$RELAY_SOCK
IMG=alpine:3.21

now() { cut -d' ' -f1 /proc/uptime; }

rm -f "$RELAY_SOCK"
socat "UNIX-LISTEN:$RELAY_SOCK,fork,ignoreeof" "UNIX-CONNECT:/var/run/docker.sock" >/dev/null 2>&1 &
sleep 1

echo "##### versions"
docker -H "$DIRECT" version --format 'client={{.Client.Version}} server={{.Server.Version}} api={{.Server.APIVersion}} os={{.Server.Os}}/{{.Server.Arch}}'
docker -H "$DIRECT" pull -q "$IMG"

# t <label> <docker host> <name> <stdin producer>
t() {
  label=$1; host=$2; name=$3; producer=$4
  docker -H "$DIRECT" rm -f "$name" >/dev/null 2>&1
  echo
  echo "##### $label"
  echo "\$ $producer | docker -H $host run -i --name $name $IMG sh"
  start=$(now)
  sh -c "$producer" | timeout 30 docker -H "$host" run -i --name "$name" "$IMG" sh 2>&1 | sed 's/^/  attached output> /'
  end=$(now)
  echo "  client returned after $(awk "BEGIN{printf \"%.1f\", $end-$start}") s"
  sleep 4
  echo "  container state : $(docker -H "$DIRECT" inspect -f '{{.State.Status}} exit={{.State.ExitCode}}' "$name" 2>&1)"
  echo "  docker logs     : $(docker -H "$DIRECT" logs "$name" 2>&1 | tr '\n' '|')"
  docker -H "$DIRECT" rm -f "$name" >/dev/null 2>&1
}

SILENT="echo 'echo start; sleep 3; echo done; exit 0'"
t "1. direct socket, stdin closed, 3 s of silence"      "$DIRECT" repro1 "$SILENT"
t "2. socat relay (ignoreeof), same test"                "$RELAY"  repro2 "$SILENT"
t "3. direct socket, stdin kept open 5 s, same script"   "$DIRECT" repro3 "(echo 'echo start; sleep 3; echo done; exit 0'; sleep 5)"
t "4. direct socket, stdin closed, output every 0.2 s"   "$DIRECT" repro4 "echo 'for i in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15; do echo tick \$i; sleep 0.2; done; echo done; exit 0'"
t "5. direct socket, stdin closed, growing silences"     "$DIRECT" repro5 "echo 'echo t0; sleep 0.2; echo after-0.2s; sleep 0.4; echo after-0.4s; sleep 0.6; echo after-0.6s; sleep 1; echo after-1s; sleep 2; echo after-2s; exit 0'"
echo
echo "##### end of reproduction"
