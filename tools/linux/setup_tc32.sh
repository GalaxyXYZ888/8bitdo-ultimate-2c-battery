set -e
mkdir -p ~/tc32work/bin && cd ~/tc32work
REV=8ec375bb95ef63b6d0a4b18008913c03e7928710
declare -A PIN=( [as]="R4fR5u4ShEOaRwypu5gC3YkvLYaldbw4zm/9XMUs5OE=" [ld]="alEF9IuYI6FEdFnctty3Szk8W8SIRlfuFiEECSQ1mLM=" [objcopy]="xa8ZUzRV+6XyOxveznOvRhITqQrJLW2xJQFz1XQoOps=" [objdump]="j1x4eaMrgkdXFNnO+Pv3v5TYpoWzd8o8B9yfYZNxP48=" )
for t in as ld objcopy objdump; do
  curl -fsSL -o bin/tc32-elf-$t "https://raw.githubusercontent.com/flyskywhy/tc32/$REV/bin/tc32-elf-$t"
  got=$(openssl dgst -sha256 -binary bin/tc32-elf-$t | base64)
  if [ "$got" = "${PIN[$t]}" ]; then echo "hash OK  $t"; else echo "HASH MISMATCH $t ($got)"; rm -f bin/tc32-elf-$t; exit 1; fi
  chmod +x bin/tc32-elf-$t
done
./bin/tc32-elf-objdump --version 2>&1 | head -2 || true
