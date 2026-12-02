#!/bin/sh
# Keep port 8080 answering (Clever Cloud checks it), then run the reproduction once.
# Its output goes to the app logs.
mkdir -p /www && echo ok > /www/index.html
httpd -p 8080 -h /www
/repro.sh 2>&1
exec sleep infinity
