# Clever Cloud Docker socket: attached output lost after 0.5 s of silence

Minimal reproduction of a behaviour of the Docker socket that Clever Cloud
exposes to a Docker application with `CC_MOUNT_DOCKER_SOCKET=true`.

A client attached to a container stops receiving the container's output when
both of these are true:

- the client has closed its input (stdin), and
- the container stays silent for more than about half a second.

The container keeps running and exits normally. Only the attached stream is
affected: the client gets no error, the output is truncated.

Observed on 2026-12-02 in the Paris region. The Docker daemon behind the
socket reported version 29.10.1.

## One-line reproduction

From the container of a Docker application that has
`CC_MOUNT_DOCKER_SOCKET=true` and the Docker CLI installed:

```sh
echo 'echo start; sleep 3; echo done; exit 0' | docker run -i alpine:3.21 sh
```

| | Output |
|---|---|
| Expected, and what a standard Docker daemon prints | `start` then `done` |
| On Clever Cloud | `start` only |

The container exits with code 0, and `docker logs` on it shows both `start`
and `done`.

## Full reproduction

This repository is a small Docker application. At startup it runs five tests
and writes the result to the application logs.

```sh
clever create --type docker socket-repro --org <your-org> --region par
clever scale --flavor XS --instances 1
clever env set CC_MOUNT_DOCKER_SOCKET true
clever deploy
clever logs --since 5m
clever delete --yes
```

Each test pipes a short shell script into `docker run -i ... sh`, the way a CI
runner does: attach, send the script, close stdin, read the output until the
container exits.

| Test | Clever Cloud | Standard Docker 29.10.1 |
|---|---|---|
| 1. stdin closed, 3 s of silence | `done` is lost | complete |
| 2. same test through a `socat` relay with `ignoreeof` | complete | complete |
| 3. stdin kept open | complete | complete |
| 4. stdin closed, one line every 0.2 s | complete | complete |
| 5. stdin closed, growing silences | lost from the 0.6 s silence on | complete |

The lines printed after silences of 0.2 s and 0.4 s arrive, so the threshold
is between 0.4 and 0.6 s.

Full outputs:

- [`output-clever-cloud.txt`](output-clever-cloud.txt): from the application
  logs on Clever Cloud.
- [`output-docker-29.10.1-standard.txt`](output-docker-29.10.1-standard.txt):
  the same script against a stock `docker:29.10.1-dind` daemon. The Docker
  client (27.3.1) and the server version are the same in both runs.

To run the script against your own Docker daemon:

```sh
docker build -t socket-repro .
docker run --rm -v /var/run/docker.sock:/var/run/docker.sock --entrypoint /repro.sh socket-repro
```

## Files

| File | Role |
|---|---|
| `Dockerfile` | Alpine image with the Docker CLI, `socat` and a small HTTP server |
| `entrypoint.sh` | Answers on port 8080, which Clever Cloud checks, then runs the tests once |
| `repro.sh` | The five tests |

## Workaround

Put a `socat` relay in front of the socket and point the client at the relay:

```sh
socat UNIX-LISTEN:/run/docker-relay.sock,fork,ignoreeof UNIX-CONNECT:/var/run/docker.sock &
echo 'echo start; sleep 3; echo done; exit 0' | docker -H unix:///run/docker-relay.sock run -i alpine:3.21 sh
```

`ignoreeof` hides the close of stdin from Clever Cloud's socket. A script sent
this way must end by itself (`exit`), because the container never sees the end
of its input.

This is what
[gitlab-runner-clever-cloud](https://github.com/IndigoReemploi/gitlab-runner-clever-cloud)
does to run GitLab CI jobs: without the relay, GitLab Runner's `docker`
executor closes stdin once the job script is sent, and any step silent for
more than half a second failed with `ERROR: Job failed: exit code 1`.

## Notes

- This is an observation of the behaviour, not an explanation of its cause.
- The reproduction was written and run with the help of an AI coding assistant
  (Claude Code), directed by a human.
